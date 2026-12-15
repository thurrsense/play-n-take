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
    wait(.5);

    const auto path=File::getCurrentWorkingDirectory().getChildFile("build/probe-tone.wav");
    juce::AudioBuffer<float> tone(2,88200);
    for(int i=0;i<88200;i++){
        float v=.025f*std::sin(MathConstants<double>::twoPi*440*i/44100)*std::min({1.f,i/220.f,(88199-i)/220.f});
        for(int ch=0;ch<2;ch++) tone.setSample(ch,i,v);
    }
    {
        auto stream=path.createOutputStream();
        if(!stream) return 7;
        stream->truncate();
        std::unique_ptr<AudioFormatWriter> wav(WavAudioFormat().createWriterFor(stream.release(),44100,2,24,{},0));
        if(!wav || !wav->writeFromAudioSampleBuffer(tone,0,88200)) return 8;
    }
    auto before=rec.history.end.load();
    auto start=Time::getMillisecondCounterHiRes();
    system("/usr/bin/afplay build/probe-tone.wav");
    wait(.5);
    juce::AudioBuffer<float> data;
    if(!rec.history.copy(data)) return 3;
    float level=data.getMagnitude(0,data.getNumSamples());
    printf("Samples %d peak %f\n",data.getNumSamples(),level);
    auto elapsed=(Time::getMillisecondCounterHiRes()-start)*.001;
    printf("elapsed %.3f audio %.3f overflow %d\n",elapsed,(rec.history.end.load()-before)/rec.rate,int(rec.dropped.load()));
    int begin=-1,last=0;
    for(int i=1;i<data.getNumSamples();i++){
        if(std::abs(data.getSample(0,i))>level*.4){
            if(begin<0)begin=i;
            last=i;
        }
    }
    if(begin<0) return 4;
    int cycles=0;
    for(int i=begin+1;i<=last;i++) if(data.getSample(0,i)>0 && data.getSample(0,i-1)<=0) ++cycles;
    double duration=(last-begin)/rec.rate;
    printf("tone %.4f seconds %.2f Hz\n",duration,cycles/duration);
    return std::abs(duration-2)<.02 && std::abs(cycles/duration-440)<2?0:5;
}
