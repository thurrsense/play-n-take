#include "Main.mm"
#import <AppKit/AppKit.h>
int main(int argc,char** argv){
    ScopedJuceInitialiser_GUI gui;
    @autoreleasepool {
        Recorder r;r.rate=48000;
        auto tone=[&](double hz){
            auto path=Recorder::newFile();
            juce::AudioBuffer<float> b(2,48000*12);
            for(int i=0;i<b.getNumSamples();i++) for(int c=0;c<2;c++)
                b.setSample(c,i,.016*sin(MathConstants<double>::twoPi*hz*i/48000));
            r.createWav(path)->writeFromAudioSampleBuffer(b,0,b.getNumSamples());
            return path;
        };
        auto wanted=tone(440),other=tone(770);
        auto* sound=[[NSSound alloc] initWithContentsOfFile:[NSString stringWithUTF8String:other.getFullPathName().toRawUTF8()] byReference:NO];
        if(![sound play]) return 9;
        NSTask* player=[NSTask new];
        player.executableURL=[NSURL fileURLWithPath:@"/usr/bin/afplay"];
        player.arguments=@[[NSString stringWithUTF8String:wanted.getFullPathName().toRawUTF8()]];
        if(![player launchAndReturnError:nil])return 10;
        auto wait=[](double t){[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:t]];};
        wait(.7);
        for(auto& src:audioSources(getpid()))for(auto obj:src.objects){
            pid_t pid=0;UInt32 n=sizeof(pid);
            AudioObjectPropertyAddress addr{kAudioProcessPropertyPID,kAudioObjectPropertyScopeGlobal,0};
            AudioObjectGetPropertyData(obj,&addr,0,nullptr,&n,&pid);
            if(pid==player.processIdentifier)r.target=String::fromUTF8(src.id.c_str());
        }
        if(argc==2 && String(argv[1])=="--output"){
            r.target.clear();
            AudioDeviceID device=0;
            UInt32 size=sizeof(device);
            AudioObjectPropertyAddress addr{kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,0};
            if(!AudioObjectGetPropertyData(kAudioObjectSystemObject,&addr,0,nullptr,&size,&device)){
                CFStringRef uid=nullptr;
                size=sizeof(uid);addr.mSelector=kAudioDevicePropertyDeviceUID;
                if(!AudioObjectGetPropertyData(device,&addr,0,nullptr,&size,&uid) && uid){
                    NSString* name=CFBridgingRelease(uid);
                    auto target="output:0:"+std::string(name.UTF8String);
                    for(auto& output:stereoOutputs())if(output.id==target)r.target=String::fromUTF8(target.c_str());
                }
            }
        }
        int result=1;
        if(!r.target.isEmpty() && r.arm(true,48000,5)){
            for(int i=0;i<80 && !r.pipe->state;++i)wait(.1);
            printf("capture state %d\n",r.pipe->state.load());
            if(r.connect(5)){
                wait(1.7);
                juce::AudioBuffer<float> data;
                if(r.history.copy(data)){
                    auto level=[&](double f){
                        std::complex<double> sum{};
                        int n=std::min(data.getNumSamples(),int(r.rate));
                        for(int i=0;i<n;++i)sum+=double(data.getSample(0,data.getNumSamples()-n+i))*std::polar(1.,i*2*MathConstants<double>::pi*f/r.rate);
                        return std::abs(sum)*2/n;
                    };
                    printf("440 Hz %.6f 770 Hz %.6f\n",level(440),level(770));
                    if(level(440)>.0001 && level(770)<level(440)*.02)result=0;
                }
            }
        }
        r.disarm();[sound stop];if(player.running)[player terminate];
        wanted.deleteFile();other.deleteFile();
        r.target="unavailable.test.app";
        if(!r.arm(true,48000,5))return 11;
        for(int i=0;i<30 && !r.pipe->state;++i)wait(.1);
        printf("missing app state %d\n",r.pipe->state.load());
        if(r.pipe->state!=-3)return 12;
        return result;
    }
}
