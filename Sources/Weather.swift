import Foundation

enum WeatherLookup {
    static func city(_ text:String)->String? {
        let w=Awareness.words(text)
        guard w.range(of:#"\b(weather|forecast|temperature|rain|raining|sunny)\b"#,options:.regularExpression) != nil else {return nil}
        guard w.range(of:#"^(what|how|is|will|does|tell|check|show|weather|forecast|temperature|can|could)\b"#,options:.regularExpression) != nil else {return nil}
        // Educational questions are not current weather requests.
        if ["what is weather","what is temperature","how does weather","what causes rain","how is rain formed","what is the temperature of","what is the weathering"].contains(where:{w==$0 || w.hasPrefix($0+" ")}) {return nil}
        if let range=w.range(of:#"\b(?:in|for|at) [a-z][a-z ]{1,70}$"#,options:.regularExpression) {
            let value=String(w[range]).split(separator:" ").dropFirst().joined(separator:" ")
                .replacingOccurrences(of:#"\s+(right now|today|tomorrow|this week|now)$"#,with:"",options:.regularExpression)
            if !["here","my area","my city","the morning","the evening","the afternoon"].contains(value) {return value}
        }
        return ""
    }
    private struct Geo:Decodable {
        struct Place:Decodable {let name:String;let country:String?;let latitude:Double;let longitude:Double}
        let results:[Place]?
    }
    struct Forecast:Decodable {
        struct Current:Decodable {let temperature_2m:Double;let weather_code:Int;let wind_speed_10m:Double}
        struct Daily:Decodable {let temperature_2m_max:[Double];let temperature_2m_min:[Double];let precipitation_probability_max:[Int]}
        let current:Current
        let daily:Daily?
    }
    static func description(_ code:Int)->String {
        switch code {case 0:return "clear";case 1...2:return "partly cloudy";case 3:return "overcast";case 45...48:return "foggy";case 51...67,80...82:return "rain or showers";case 71...77,85...86:return "snow";case 95...99:return "thunderstorms";default:return "conditions unavailable"}
    }
    static func render(_ data:Data,place:String,day:Int?=nil)throws->String {
        let result=try JSONDecoder().decode(Forecast.self,from:data)
        if let day,let forecast=result.daily,forecast.temperature_2m_max.count>day,forecast.temperature_2m_min.count>day,forecast.precipitation_probability_max.count>day {
            return "\(place), \(day==1 ? "tomorrow":"today"): \(Int(forecast.temperature_2m_min[day].rounded())) to \(Int(forecast.temperature_2m_max[day].rounded())) degrees, \(forecast.precipitation_probability_max[day]) percent chance of precipitation. From Open-Meteo."
        }
        if day != nil {throw URLError(.cannotDecodeContentData)}
        let c=result.current
        return "\(place): \(Int(c.temperature_2m.rounded())) degrees Celsius, \(description(c.weather_code)), wind \(Int(c.wind_speed_10m.rounded())) kilometers per hour. From Open-Meteo."
    }
    static func fetch(_ text:String,defaultCity:String?) async -> Awareness? {
        guard let requested=city(text) else {return nil}
        let name=requested.isEmpty ? (defaultCity ?? "") : requested
        guard !name.isEmpty else {return Awareness(line:"Tell me the city, or say remember my weather city is London. I don't know your live location.")}
        var fallback=URLComponents(string:"https://duckduckgo.com/")!
        fallback.queryItems=[URLQueryItem(name:"q",value:"weather "+name)]
        do {
            var search=URLComponents(string:"https://geocoding-api.open-meteo.com/v1/search")!
            search.queryItems=[.init(name:"name",value:name),.init(name:"count",value:"1"),.init(name:"language",value:"en")]
            let geo=try JSONDecoder().decode(Geo.self,from:await Awareness.fetch(URLRequest(url:search.url!,timeoutInterval:7)))
            guard let p=geo.results?.first else {return Awareness(line:"I couldn't find that city.",source:fallback.url)}
            try Task.checkCancellation()
            var url=URLComponents(string:"https://api.open-meteo.com/v1/forecast")!
            url.queryItems=[.init(name:"latitude",value:String(p.latitude)),.init(name:"longitude",value:String(p.longitude)),.init(name:"current",value:"temperature_2m,weather_code,wind_speed_10m"),.init(name:"daily",value:"temperature_2m_max,temperature_2m_min,precipitation_probability_max"),.init(name:"forecast_days",value:"2"),.init(name:"timezone",value:"auto")]
            let data=try await Awareness.fetch(URLRequest(url:url.url!,timeoutInterval:7))
            try Task.checkCancellation()
            let w=Awareness.words(text)
            let day:Int?=w.contains("tomorrow") ? 1 : (w.contains("forecast") || w.contains("will it rain") || w.contains("today") ? 0:nil)
            return Awareness(line:try render(data,place:[p.name,p.country].compactMap{$0}.joined(separator:", "),day:day),source:URL(string:"https://open-meteo.com/"))
        } catch {return Task.isCancelled ? nil : Awareness(line:"I couldn't retrieve live weather for \(name). I've left a search link.",source:fallback.url)}
    }
}
