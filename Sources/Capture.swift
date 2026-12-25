import AVFoundation
import Foundation

// Local, bounded mono utterance; no file writes or cloud transfer. Linear
// resampling converts the actual mic sample rate to the proven 24 kHz fixture format.
struct CapturedSpeech {
    let samples:[Float]
    let rate:Double
    func normalized()->[Float] {
        guard rate>0,samples.count>1 else {return []}
        let count=Int(Double(samples.count)*24000/rate)
        guard count>0,count<=24000*20 else {return []}
        return (0..<count).map { i in
            let x=Double(i)*rate/24000
            let j=min(samples.count-1,Int(x))
            let k=min(samples.count-1,j+1)
            return samples[j]+Float(x-Double(j))*(samples[k]-samples[j])
        }
    }
}

// Pure endpoint tracker; per-tap energy with adaptive noise floor and pre-roll.
struct UtteranceBuffer {
    let rate:Double
    private(set) var recording=false
    private var noise:Float=0.0015
    private var pre=[Float]()
    private var speech=[Float]()
    private var voicedFrames=0
    private var quietFrames=0
    mutating func consume(_ samples:[Float])->CapturedSpeech? {
        guard !samples.isEmpty,rate>0 else {return nil}
        let rms=sqrt(samples.reduce(Float(0)){$0+$1*$1}/Float(samples.count))
        let cutoff=max(0.0035,min(0.025,noise*3.2))
        let loud=rms>cutoff
        let preLimit=Int(rate*0.30)
        if !recording {
            if !loud {noise=0.985*noise+0.015*rms}
            pre.append(contentsOf:samples)
            if pre.count>preLimit {pre.removeFirst(pre.count-preLimit)}
            if loud {voicedFrames+=samples.count} else {voicedFrames=max(0,voicedFrames-samples.count)}
            if voicedFrames>=Int(rate*0.10) {
                recording=true
                speech=pre
                quietFrames=0
                pre.removeAll(keepingCapacity:true)
            }
            return nil
        }
        speech.append(contentsOf:samples)
        if loud {quietFrames=0;voicedFrames+=samples.count} else {quietFrames+=samples.count}
        if quietFrames>=Int(rate*0.72) || speech.count>=Int(rate*14) {
            let valid=voicedFrames>=Int(rate*0.15)
            let clip=CapturedSpeech(samples:speech,rate:rate)
            recording=false;voicedFrames=0;quietFrames=0
            speech.removeAll(keepingCapacity:true)
            return valid ? clip:nil
        }
        return nil
    }
}

final class Feed:@unchecked Sendable {
    private let lock=NSLock()
    private var buffer:UtteranceBuffer?
    private var clip:CapturedSpeech?
    private var packets=0
    private var peak:Float=0
    func configure(rate:Double) {
        lock.lock();defer{lock.unlock()}
        buffer=UtteranceBuffer(rate:rate);clip=nil;packets=0;peak=0
    }
    func disable(){lock.lock();buffer=nil;clip=nil;packets=0;peak=0;lock.unlock()}
    func clear(){lock.lock();defer{lock.unlock()};if let rate=buffer?.rate{buffer=UtteranceBuffer(rate:rate)};clip=nil}
    func sample()->(packets:Int,peak:Float,recording:Bool,clip:CapturedSpeech?) {
        lock.lock();defer{lock.unlock()}
        let value=(packets,peak,buffer?.recording ?? false,clip)
        packets=0;peak=0;clip=nil
        return value
    }
    func append(_ b:AVAudioPCMBuffer) {
        guard let channels=b.floatChannelData,b.frameLength>0 else{return}
        let n=Int(b.frameLength),ch=max(1,Int(b.format.channelCount)),stride=b.stride
        // Use first mic channel, not an average that can cancel phased channels.
        var samples=[Float](repeating:0,count:n)
        var high:Float=0
        for i in 0..<n {
            let x=channels[0][i*stride]
            samples[i]=x.isFinite ? x:0
            high=max(high,abs(samples[i]))
        }
        _=ch
        lock.lock();defer{lock.unlock()}
        packets+=1;peak=max(peak,high)
        if let ready=buffer?.consume(samples) {clip=ready}
    }
}
