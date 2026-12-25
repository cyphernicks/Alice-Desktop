import CoreAudio
import Foundation

enum BraveAudio {
    // Query output state only. No audio buffers, taps or recordings.
    static func active()->Bool {
        func address(_ key:AudioObjectPropertySelector)->AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector:key,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        }
        let system=AudioObjectID(kAudioObjectSystemObject)
        var list=address(kAudioHardwarePropertyProcessObjectList)
        var size:UInt32=0
        guard AudioObjectGetPropertyDataSize(system,&list,0,nil,&size)==noErr,size>0 else {return false}
        var ids=[AudioObjectID](repeating:0,count:Int(size)/MemoryLayout<AudioObjectID>.stride)
        guard AudioObjectGetPropertyData(system,&list,0,nil,&size,&ids)==noErr else {return false}
        for id in ids {
            var flag:UInt32=0
            var key=address(kAudioProcessPropertyIsRunningOutput)
            size=UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id,&key,0,nil,&size,&flag)==noErr,flag != 0 else {continue}
            key=address(kAudioProcessPropertyBundleID)
            var value:Unmanaged<CFString>?
            size=UInt32(MemoryLayout.size(ofValue:value))
            guard AudioObjectGetPropertyData(id,&key,0,nil,&size,&value)==noErr,let bundle=value?.takeRetainedValue() as String? else {continue}
            if bundle=="com.brave.Browser" || bundle.hasPrefix("com.brave.Browser.") {return true}
        }
        return false
    }
}
