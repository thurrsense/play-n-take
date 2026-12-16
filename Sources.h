#pragma once
#import <AppKit/AppKit.h>
#import <CoreAudio/CoreAudio.h>
#include <vector>
#include <string>
#include <map>

struct Source {
    std::string id,label;
    std::vector<AudioObjectID> objects;
};
inline std::vector<Source> audioSources(pid_t host){
    AudioObjectPropertyAddress addr{kAudioHardwarePropertyProcessObjectList,kAudioObjectPropertyScopeGlobal,0};
    UInt32 bytes=0;
    if(AudioObjectGetPropertyDataSize(kAudioObjectSystemObject,&addr,0,nullptr,&bytes))return {};
    std::vector<AudioObjectID> list(bytes/sizeof(AudioObjectID));
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&addr,0,nullptr,&bytes,list.data()))return {};
    std::map<std::string,Source> groups;
    for(auto obj:list){
        pid_t pid=0;UInt32 n=sizeof(pid);
        addr.mSelector=kAudioProcessPropertyPID;
        if(!obj || AudioObjectGetPropertyData(obj,&addr,0,nullptr,&n,&pid) || pid<=1 || pid==host || pid==getpid())continue;
        CFStringRef cf=nullptr;
        addr.mSelector=kAudioProcessPropertyBundleID;n=sizeof(cf);
        AudioObjectGetPropertyData(obj,&addr,0,nullptr,&n,&cf);
        NSString* bundle=CFBridgingRelease(cf);
        auto* app=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        NSString* title=app.localizedName;
        // Nested browser helpers can belong to the same outer application.
        NSString* path=app.bundleURL.path;
        if(path && [path containsString:@".app/"]){
            auto range=[path rangeOfString:@".app/"];
            auto* outer=[path substringToIndex:range.location+4];
            auto* owner=[NSBundle bundleWithPath:outer];
            if(owner.bundleIdentifier){bundle=owner.bundleIdentifier; title=outer.lastPathComponent.stringByDeletingPathExtension;}
        }
        if(!bundle.length)bundle=app.bundleIdentifier;
        NSString* key=bundle.length?bundle:[NSString stringWithFormat:@"pid-%d",pid];
        if(!title.length)title=bundle.length?bundle:key;
        auto& source=groups[key.UTF8String];
        source.id=key.UTF8String;source.label=title.UTF8String;
        source.objects.push_back(obj);
    }
    std::vector<Source> result;
    for(auto& pair:groups)result.push_back(pair.second);
    return result;
}

// A device tap follows one output stream, not the system's default routing.
inline std::vector<Source> stereoOutputs(){
    std::vector<Source> result;
    AudioObjectPropertyAddress addr{kAudioHardwarePropertyDevices,kAudioObjectPropertyScopeGlobal,0};
    UInt32 size=0;
    if(AudioObjectGetPropertyDataSize(kAudioObjectSystemObject,&addr,0,nullptr,&size))return {};
    std::vector<AudioDeviceID> devices(size/sizeof(AudioDeviceID));
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&addr,0,nullptr,&size,devices.data()))return {};
    for(auto device:devices){
        auto text=[device](AudioObjectPropertySelector key)->std::string{
            AudioObjectPropertyAddress prop{key,kAudioObjectPropertyScopeGlobal,0};
            CFStringRef cf=nullptr;UInt32 bytes=sizeof(cf);
            if(AudioObjectGetPropertyData(device,&prop,0,nullptr,&bytes,&cf) || !cf)return {};
            NSString* value=CFBridgingRelease(cf);
            return value.UTF8String;
        };
        auto uid=text(kAudioDevicePropertyDeviceUID),label=text(kAudioObjectPropertyName);
        if(uid.empty() || label.empty())continue;
        addr={kAudioDevicePropertyStreams,kAudioDevicePropertyScopeOutput,0};
        if(AudioObjectGetPropertyDataSize(device,&addr,0,nullptr,&size) || !size)continue;
        std::vector<AudioStreamID> streams(size/sizeof(AudioStreamID));
        if(AudioObjectGetPropertyData(device,&addr,0,nullptr,&size,streams.data()))continue;
        for(size_t i=0;i<streams.size();++i){
            AudioStreamBasicDescription fmt{};
            UInt32 bytes=sizeof(fmt);
            AudioObjectPropertyAddress format{kAudioStreamPropertyVirtualFormat,kAudioObjectPropertyScopeGlobal,0};
            if(AudioObjectGetPropertyData(streams[i],&format,0,nullptr,&bytes,&fmt) || fmt.mChannelsPerFrame!=2)continue;
            result.push_back({"output:"+std::to_string(i)+":"+uid,label+(streams.size()>1?" / "+std::to_string(i+1):""),{}});
        }
    }
    return result;
}
