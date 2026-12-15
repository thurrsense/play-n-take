#pragma once
#include <juce_dsp/juce_dsp.h>
#include <future>

namespace harmony {
using Profile=std::array<double,12>;
struct Frame {
    std::vector<int> midi;
    String notes, chord;
    Profile chroma{};
    int root=-1;
    float peak=0;
};
struct Result {
    int bpm=0;
    std::vector<Frame> frames;
    String key;
    double duration=0;
};
inline String name(int midi){
    return MidiMessage::getMidiNoteName(midi,true,false,4);
}
struct Analyzer {
    static constexpr int N=8192;
    dsp::FFT fft{13};
    std::vector<float> bins=std::vector<float>(2*N);
    Frame analyze(const juce::AudioBuffer<float>& input,int start,int length,double rate){
        Frame frame;
        if(length<rate*.055) return frame;
        int stride=std::max(1,int(rate/12000)),n=std::min(N,length/stride);
        double binHz=rate/(stride*N);
        std::array<double,128> strength{};
        for(int ch=0;ch<input.getNumChannels();++ch){
            auto* src=input.getReadPointer(ch,start);
            std::fill(bins.begin(),bins.end(),0);
            for(int i=0;i<n;++i){
                float x=0;
                for(int k=0;k<stride;++k) x+=src[i*stride+k];
                bins[i]=x/stride*(.5-.5*std::cos(MathConstants<double>::twoPi*i/n));
            }
            fft.performFrequencyOnlyForwardTransform(bins.data(),true);
            int top=std::min(N/2-1,int(3100/binHz));
            float peak=*std::max_element(bins.begin()+1,bins.begin()+top);
            if(peak<n*.000025f) continue;
            // Interpolate spectral peaks before assigning pitches to semitones.
            double total=0,tonal=0;
            for(int i=1;i<top;++i) total+=bins[i]*bins[i];
            std::array<double,128> channel{};
            for(int i=2;i<top;++i){
                double a=bins[i-1],b=bins[i],c=bins[i+1];
                if(b<peak*.09 || b<=a || b<c) continue;
                double hz=(i+.5*(a-c)/(a-2*b+c))*binHz;
                if(hz<27) continue;
                double note=69+12*std::log2(hz/440);
                int m=int(std::round(note));
                if(m<0 || m>=128) continue;
                channel[m]=std::max(channel[m],b*(1-.5*std::abs(note-m)));
                tonal+=b*b;
            }
            if(peak*peak*top<total*16 || tonal*N/n<total*.16) continue;
            for(int m=0;m<128;++m) strength[m]=std::max(strength[m],channel[m]);
        }
        double high=*std::max_element(strength.begin(),strength.end());
        if(!high) return frame;
        // Reduce overtones, retaining independently strong upper voices.
        std::vector<int> pitches;
        for(int m=0;m<128;++m){
            if(strength[m]<high*.16) continue;
            double v=strength[m]/high;
            for(int lower:pitches){
                double ratio=std::exp2((m-lower)/12.);
                if(ratio<9 && std::abs(ratio-std::round(ratio))<.025*ratio && strength[lower]>=strength[m]*.82){
                    v*=.15; break;
                }
            }
            if(v<.16) continue;
            pitches.push_back(m);
            frame.chroma[m%12]=std::max(frame.chroma[m%12],std::sqrt(v));
        }
        std::sort(pitches.begin(),pitches.end(),[&](int a,int b){return strength[a]>strength[b];});
        if(pitches.size()>4) pitches.resize(4);
        std::sort(pitches.begin(),pitches.end());
        frame.midi=pitches;
        for(int m:pitches) frame.notes+=(frame.notes.isEmpty()?"":" ")+MidiMessage::getMidiNoteName(m,true,true,4);
        struct Shape{const char* suffix;int third,fifth,extra;};
        static const Shape shapes[]={{"",4,7,0},{"m",3,7,0},{"dim",3,6,0},{"aug",4,8,0},{"sus4",5,7,0},{"sus2",2,7,0},{"7",4,7,10},{"maj7",4,7,11},{"m7",3,7,10},{"m7b5",3,6,10},{"dim7",3,6,9},{"mMaj7",3,7,11}};
        double norm=0,best=0,second=0;
        for(double v:frame.chroma) norm+=v*v;
        for(int root=0;root<12;++root) for(auto shape:shapes){
            auto at=[&](int i){return frame.chroma[(root+i)%12];};
            if(!at(0)||!at(shape.third)||!at(shape.fifth)||(shape.extra&&!at(shape.extra))) continue;
            double sum=at(0)+at(shape.third)+at(shape.fifth)+(shape.extra?at(shape.extra):0);
            double score=sum/std::sqrt(norm*(shape.extra?4:3));
            if(!pitches.empty() && pitches.front()%12==root) score+=.03;
            if(score>best){
                second=best;best=score;frame.chord=name(root)+shape.suffix;frame.root=root;
            }else second=std::max(second,score);
        }
        if(best<.77){frame.chord.clear();frame.root=-1;}
        else if(best<.91 || best-second<.025) frame.chord+=" ?";
        return frame;
    }
    static String keyOf(const std::vector<Frame>& frames){
        Profile sum{};
        for(auto& f:frames) for(int i=0;i<12;i++)
            sum[i]+=f.chroma[i]+(f.root==i?.35:0);
        double mean=0,var=0;
        for(double v:sum) mean+=v/12;
        if(!mean || std::count_if(sum.begin(),sum.end(),[&](double v){return v>mean*.25;})<4) return {};
        for(double v:sum) var+=(v-mean)*(v-mean);
        if(var<1e-8) return {};
        // Krumhansl-Kessler major and minor pitch-class profiles.
        static const Profile profiles[]={{6.35,2.23,3.48,2.33,4.38,4.09,2.52,5.19,2.39,3.66,2.29,2.88},
            {6.33,2.68,3.52,5.38,2.60,3.53,2.54,4.75,3.98,2.69,3.34,3.17}};
        double best=-1,second=-1;String key;
        for(int mode=0;mode<2;++mode) for(int root=0;root<12;++root){
            double avg=0,num=0,den=0;
            for(double v:profiles[mode])avg+=v/12;
            for(int i=0;i<12;++i){
                double x=profiles[mode][i]-avg;
                num+=x*(sum[(i+root)%12]-mean);den+=x*x;
            }
            double score=num/std::sqrt(den*var);
            if(score>best){second=best;best=score;key=name(root)+(mode?" minor":" major");}
            else second=std::max(second,score);
        }
        if(best<.5) return {};
        return key+((best-second<.08 || best<.7)?" ?":"");
    }
    Result run(const juce::AudioBuffer<float>& audio,double rate,File file={},int first=0,int last=0){
        Result out;
        std::unique_ptr<AudioFormatReader> reader;
        if(file!=File()){
            auto stream=file.createInputStream();
            if(!stream) return out;
            reader.reset(WavAudioFormat().createReaderFor(stream.release(),true));
            if(!reader) return out;
            rate=reader->sampleRate;
            if(last>first)reader.reset(new AudioSubsectionReader(reader.release(),first,last-first,true));
        }
        int64_t total=reader?reader->lengthInSamples:audio.getNumSamples();
        if(rate<=0 || !total) return out;
        out.duration=total/rate;
        out.bpm=edits::tempo(audio,reader.get(),rate);
        int count=jlimit(1,320,int(std::ceil(out.duration*5)));
        int n=int(std::min<int64_t>(total,int(rate*.32)));
        juce::AudioBuffer<float> block(2,n);
        for(int i=0;i<count;++i){
            auto start=jlimit<int64_t>(0,total-n,int64_t((i+.5)*total/count)-n/2);
            if(reader && !reader->read(&block,0,n,start,true,true)) return {};
            auto& src=reader?block:audio;
            int offset=reader?0:int(start);
            auto f=analyze(src,offset,n,rate);
            f.peak=src.getMagnitude(offset,n);
            out.frames.push_back(f);
        }
        if(out.duration>=1.5) out.key=keyOf(out.frames);
        return out;
    }
};
}
