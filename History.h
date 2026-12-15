#pragma once

// One audio producer. Extra space lets the editor copy the last published
// window while the next block is arriving.
struct History {
    struct Stereo { float l,r; };
    static_assert(std::atomic<Stereo>::is_always_lock_free);
    std::unique_ptr<std::atomic<Stereo>[]> samples;
    std::atomic<int64_t> end{0};
    int capacity=0, window=0;

    void reset(double rate,int seconds){
        window=int(rate*seconds);
        capacity=window+int(rate);
        samples=std::make_unique<std::atomic<Stereo>[]>(capacity);
        end=0;
    }
    void append(const float* l,const float* r,int count){
        auto pos=end.load(std::memory_order_relaxed);
        int index=int(pos%capacity);
        for(int i=0;i<count;++i){
            samples[index].store({l[i],r[i]},std::memory_order_relaxed);
            if(++index==capacity) index=0;
        }
        end.store(pos+count,std::memory_order_release);
    }
    bool copy(juce::AudioBuffer<float>& dest){
        auto stop=end.load(std::memory_order_acquire);
        int n=int(std::min<int64_t>(stop,window));
        if(!n) return false;
        dest.setSize(2,n,false,false,true);
        int index=int((stop-n)%capacity);
        auto* l=dest.getWritePointer(0);
        auto* r=dest.getWritePointer(1);
        for(int i=0;i<n;++i){
            auto pair=samples[index].load(std::memory_order_relaxed);
            l[i]=pair.l; r[i]=pair.r;
            if(++index==capacity) index=0;
        }
        return end.load()-stop<=capacity-n;
    }
};
