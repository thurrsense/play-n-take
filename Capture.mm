#import <Foundation/Foundation.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/CoreAudio.h>

#import <AppKit/AppKit.h>
#include <algorithm>
#include <sys/stat.h>
#include "Bridge.h"
#include "Sources.h"

struct Capture {
    Bridge* pipe;
    AudioObjectID tap=0, device=0;
    AudioDeviceIOProcID proc=nullptr;
    void push(const float* l,const float* r,int n){pipe->push(l,r,n);}
    void capture(const AudioBufferList* in){
        if(!in || !in->mNumberBuffers) return;
        auto& a=in->mBuffers[0];
        auto* x=(float*)a.mData;
        if(!x) return;
        if(a.mNumberChannels==1 && in->mNumberBuffers==2){
            auto& b=in->mBuffers[1];
            if(b.mData) push(x,(float*)b.mData,std::min(a.mDataByteSize,b.mDataByteSize)/4);
        } else if(a.mNumberChannels==2){
            float l[1024],r[1024];
            for(int left=a.mDataByteSize/8;left>0;){
                int n=std::min(left,1024);
                for(int i=0;i<n;++i){ l[i]=*x++; r[i]=*x++; }
                push(l,r,n); left-=n;
            }
        } else pipe->state=-2;
    }
    bool openTap(pid_t pid,const std::string& target){
        CATapDescription* desc=nil;
        if(target.empty() || target.rfind("output:",0)==0){
        AudioObjectID host=0;
        UInt32 size=sizeof(host);
        AudioObjectPropertyAddress addr{kAudioHardwarePropertyTranslatePIDToProcessObject,kAudioObjectPropertyScopeGlobal,0};
        if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&addr,sizeof(pid),&pid,&size,&host)||!host) return false;
        if(target.empty())desc=[[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:@[@(host)]];
        else{
            for(auto& output:stereoOutputs()){
                if(output.id!=target)continue;
                auto split=target.find(':',7);
                NSString* uid=[NSString stringWithUTF8String:target.c_str()+split+1];
                desc=[[CATapDescription alloc] initExcludingProcesses:@[@(host)] andDeviceUID:uid withStream:atoi(target.c_str()+7)];
                break;
            }
            if(!desc){pipe->state=-3;return false;}
        }
        }else{
            NSMutableArray<NSNumber*>* ids=[NSMutableArray array];
            for(auto& source:audioSources(pid))
                if(source.id==target) for(auto idValue:source.objects) [ids addObject:@(idValue)];
            if(!ids.count){pipe->state=-3;return false;}
            desc=[[CATapDescription alloc] initStereoMixdownOfProcesses:ids];
        }
        desc.name=@"PlayNTake";
        desc.privateTap=YES;
        if(AudioHardwareCreateProcessTap(desc,&tap)) return false;
        NSDictionary* config=@{@"uid":NSUUID.UUID.UUIDString,@"name":@"PlayNTake",@"private":@YES,
            @"tapautostart":@YES,@"taps":@[@{@"uid":desc.UUID.UUIDString,@"drift":@YES}]};
        if(AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)config,&device)) return false;
        AudioObjectPropertyAddress addr={kAudioDevicePropertyStreamFormat,kAudioObjectPropertyScopeInput,0};
        AudioStreamBasicDescription fmt{};
        UInt32 size=sizeof(fmt);
        if(AudioObjectGetPropertyData(device,&addr,0,nullptr,&size,&fmt)
           || fmt.mFormatID!=kAudioFormatLinearPCM || !(fmt.mFormatFlags&kAudioFormatFlagIsFloat)
           || fmt.mBitsPerChannel!=32 || fmt.mChannelsPerFrame!=2) return false;
        pipe->rate=fmt.mSampleRate;
        return true;
    }

    bool start(){
        {
            if(AudioDeviceCreateIOProcIDWithBlock(&proc,device,nullptr,
                ^(const AudioTimeStamp*,const AudioBufferList* input,const AudioTimeStamp*,AudioBufferList*,const AudioTimeStamp*){ this->capture(input); })) return false;
            if(AudioDeviceStart(device,proc)) return false;
        }

        return true;
    }
    ~Capture(){
        if(proc){ AudioDeviceStop(device,proc); AudioDeviceDestroyIOProcID(device,proc); proc=nullptr; }
        if(device){ AudioHardwareDestroyAggregateDevice(device); device=0; }
        if(tap){ AudioHardwareDestroyProcessTap(tap); tap=0; }

    }
};
int main(int argc,char** argv){
    @autoreleasepool {
        if((argc!=3 && argc!=4) || strncmp(argv[1],"/pnt-",5)) return 1;
        pid_t pid=atoi(argv[2]);
        if(pid<=1 || kill(pid,0)) return 2;
        int fd=shm_open(argv[1],O_RDWR,0);
        struct stat st{};
        if(fd<0 || fstat(fd,&st) || st.st_size<sizeof(Bridge) || st.st_uid!=getuid()) return 3;
        auto* pipe=Bridge::map(fd);
        if(!pipe || pipe->quit) return 4;
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        Capture cap{pipe};
        if(!cap.openTap(pid,argc==4?argv[3]:"") || !cap.start()){if(!pipe->state)pipe->state=-1;return 5;}
        pipe->state=1;
        while(!pipe->quit && !kill(pid,0)){
            @autoreleasepool {
                [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
            }
        }
        return 0;
    }
}
