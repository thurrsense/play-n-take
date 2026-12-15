#include "Main.mm"
int main(){
    ScopedJuceInitialiser_GUI gui;
    AudioObjectID dev=0; UInt32 size=sizeof(dev);
    AudioObjectPropertyAddress addr{kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,0};
    AudioObjectGetPropertyData(kAudioObjectSystemObject,&addr,0,nullptr,&size,&dev);
    Recorder rec;
    if(!rec.arm(true,48000,5)) return 1;
    auto wait=[](double seconds){
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
    };
    for(int i=0;i<200 && !rec.pipe->state;++i) wait(.1);
    printf("Capture state %d, rate %.0f\n",rec.pipe->state.load(),rec.pipe->rate);
    if(!rec.connect(5)) return 2;
    wait(1);
    system("/usr/bin/afplay -v 0.25 /System/Library/Sounds/Glass.aiff");
    wait(.5);
    juce::AudioBuffer<float> data;
    if(!rec.history.copy(data)) return 3;
    float level=data.getMagnitude(0,data.getNumSamples());
    printf("Samples %d peak %f\n",data.getNumSamples(),level);
    return level>0?0:4;
}
