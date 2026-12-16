#pragma once
namespace edits {
using Buffer=juce::AudioBuffer<float>;
inline std::unique_ptr<AudioFormatReader> openAudio(const File& file){
    if(file.hasFileExtension("mp3")){
        CoreAudioFormat mp3(CoreAudioFormat::StreamKind::kMp3);
        if(auto input=file.createInputStream())
            if(auto* reader=mp3.createReaderFor(input.release(),true))return std::unique_ptr<AudioFormatReader>(reader);
    }
    AudioFormatManager formats;
    formats.registerBasicFormats();
    return std::unique_ptr<AudioFormatReader>(formats.createReaderFor(file));
}

// Detect rises in the visible envelope. Zooming increases time resolution.
inline std::vector<int> attacks(const float* peaks,int width,int span,double rate){
    std::vector<int> result;
    if(span<=0 || rate<=0 || width<=0)return result;
    const float floor=std::max(.003f,.075f*(*std::max_element(peaks,peaks+width)));
    int gap=std::max(5,int(.07*rate*width/span));
    float envelope=0;
    for(int i=0;i<width;++i){
        if(peaks[i]>floor && peaks[i]>envelope*1.9f && i>=2 && width-i>=2 &&
           (result.empty() || i-result.back()>=gap))result.push_back(i);
        envelope=std::max(peaks[i],envelope*.84f);
    }
    return result;
}
// Estimate periodicity from positive energy changes at ~200 samples/second.
inline int tempo(const Buffer& input,AudioFormatReader* reader,double rate){
    int hop=std::max(1,int(rate/200+.5));
    int64_t total=reader?reader->lengthInSamples:input.getNumSamples();
    int count=int(std::min<int64_t>(total/hop,12000));
    if(count<600)return 0;
    Buffer cache(2,hop*64);
    std::vector<double> onset(count);
    double previous=0,energy=0;
    std::array<double,6> recent{};
    for(int i=0;i<count;++i){
        if(reader && i%64==0 && !reader->read(&cache,0,hop*std::min(64,count-i),i*hop,true,true))return 0;
        auto& src=reader?cache:input;
        int offset=(reader?i%64:i)*hop;
        double rms=0;
        for(int ch=0;ch<src.getNumChannels();++ch)
            rms=std::max(rms,double(src.getRMSLevel(ch,offset,hop)));
        recent[i%6]=rms*rms;
        double power=0;
        for(auto v:recent)power+=v;
        double cur=std::log1p(100*std::sqrt(power/6));
        onset[i]=i>=6?std::max(0.,cur-previous-.035):0.;
        previous=.8*cur+.2*previous;
        energy+=onset[i]*onset[i];
    }
    if(energy<.001)return 0;
    std::vector<double> score(205);
    int best=0;
    for(int lag=63;lag<=200;++lag){
        double v=0;
        for(int i=lag+1;i<count-1;++i)
            v+=onset[i]*(onset[i-lag]+.65*(onset[i-lag-1]+onset[i-lag+1]));
        score[lag]=v/energy;
        if(score[lag]>score[best])best=lag;
    }
    if(score[best]<.23)return 0;
    double delta=0,weight=0;
    for(int k=-2;k<=2;++k){delta+=k*score[best+k];weight+=score[best+k];}
    return int(std::round(60*rate/hop/(best+delta/weight)));
}

struct Clip {
    const Buffer& input;
    int first,last;
    std::unique_ptr<AudioFormatReader> reader;
    bool open(File f){
        reader=openAudio(f);
        if(!reader || reader->lengthInSamples>INT_MAX)return false;
        first=0;last=int(reader->lengthInSamples);return true;
    }
    bool read(Buffer& b,int pos,int n){
        if(reader)return reader->read(&b,0,n,pos,true,true);
        for(int c=0;c<2;++c)b.copyFrom(c,0,input,c,pos,n);
        return true;
    }
    bool trim(double rate){
        Buffer b(2,8192);
        // Keep 5 ms around the first and last samples above -54 dBFS.
        int pad=int(rate*.005);
        for(bool backwards:{false,true}){
            int remaining=last-first;
            bool found=false;
            while(remaining>0 && !found){
                int n=std::min(remaining,8192);
                int start=backwards?first+remaining-n:last-remaining;
                if(!read(b,start,n))return false;
                for(int j=0;j<n;++j){
                    int k=backwards?n-1-j:j;
                    if(std::max(std::abs(b.getSample(0,k)),std::abs(b.getSample(1,k)))<.002f)continue;
                    if(backwards)last=std::min(last,start+k+1+pad);
                    else first=std::max(first,start+k-pad);
                    found=true;break;
                }
                remaining-=n;
            }
        }
        return true;
    }
    bool processed(Buffer& b,int pos,int n,bool reverse,double rate){
        if(!read(b,reverse?last-pos-n:first+pos,n))return false;
        if(reverse)b.reverse(0,n);
        int fade=std::min(int(rate*.003),(last-first-1)/2);
        if(fade>0)for(int i=0;i<n;++i){
            int d=std::min(pos+i,last-first-1-pos-i);
            if(d<fade)b.applyGain(i,1,float(d)/fade);
        }
        return true;
    }
    File render(Recorder& rec,bool cut,bool reverse,bool favorite=false){
        if(first<0 || last<=first || (!reader && last>input.getNumSamples()))return {};
        double rate=reader?reader->sampleRate:rec.rate;
        if(cut && !trim(rate))return {};
        auto file=Recorder::newFile(favorite);
        auto writer=rec.createWav(file,rate);
        if(!writer)return {};
        Buffer b(2,16384);
        for(int pos=0;pos<last-first;){
            int n=std::min(16384,last-first-pos);
            if(!processed(b,pos,n,reverse,rate))break;
            if(!writer->writeFromAudioSampleBuffer(b,0,n))break;
            pos+=n;
            if(pos==last-first && writer->flush())return file;
        }
        writer.reset();file.deleteFile();return {};
    }
};
}
