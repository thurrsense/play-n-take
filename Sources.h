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
