#pragma once
// Disk access and edits run on a producer thread. The host only reads
// published stereo frames, interpolating at its own sample rate.
struct Audition {
    static constexpr int capacity=65536;
    edits::Buffer ring{2,capacity};
    std::atomic<int64_t> readPos{0},written{0};
    std::atomic<int> cursor{-1};
    std::atomic<bool> active{false},finished{false},failed{false};
    std::thread producer;
    SpinLock gate;
    double sourceRate=0,position=0;
    int start=0,end=0;
    int displayStart=0;
    ~Audition(){stop();}
    void stop(){
        {SpinLock::ScopedLockType lock(gate);active=false;cursor=-1;}
        if(producer.joinable())producer.join();
    }
    void play(const edits::Buffer& view,File path,int lo,int hi,double rate,bool trim,bool reverse,bool repeat=false,int timelineStart=-1){
        stop();
        if(hi<=lo || rate<=0)return;
        edits::Buffer copy;
        if(path==File()){
            if(hi>view.getNumSamples())return;
            copy.setSize(2,hi-lo);
            for(int c=0;c<2;++c)copy.copyFrom(c,0,view,c,lo,hi-lo);
        }
        readPos=written=0;finished=failed=false;
        position=0;sourceRate=rate;
        active=true;
        producer=std::thread([this,buf=std::move(copy),path,lo,hi,trim,reverse,rate,repeat,timelineStart]{
            edits::Clip clip{buf,0,hi-lo,{}};
            if(path!=File()){
                if(!clip.open(path)||hi>clip.last){failed=true;finished=true;return;}
                clip.first=lo;clip.last=hi;
            }
            if(trim && !clip.trim(rate)){failed=true;finished=true;return;}
            start=clip.first+(path==File()?lo:0);
            end=clip.last+(path==File()?lo:0);
            displayStart=(timelineStart<0?lo:timelineStart)+(reverse?hi-end:start-lo);
            edits::Buffer chunk(2,4096);
            const int length=end-start;
            int64_t sent=0;
            while(active && (repeat || sent<length)){
                int offset=int(sent%capacity);
                int pos=int(sent%length);
                int n=std::min({4096,capacity-offset,length-pos});
                if(sent+n-readPos>capacity){std::this_thread::sleep_for(std::chrono::milliseconds(2));continue;}
                if(!clip.processed(chunk,pos,n,reverse,rate)){failed=true;break;}
                for(int c=0;c<2;++c)ring.copyFrom(c,offset,chunk,c,0,n);
                sent+=n;written=sent;
            }
            finished=true;
        });
    }
    void mix(edits::Buffer& b,double hostRate){
        SpinLock::ScopedTryLockType lock(gate);
        if(!lock.isLocked() || !active || hostRate<=0 || !b.getNumChannels())return;
        const bool done=finished.load();
        const int64_t limit=written.load();
        for(int i=0;i<b.getNumSamples();++i){
            int64_t j=int64_t(position);
            if(j>=limit || (!done && j+1>=limit)){
                if(done){active=false;cursor=-1;}
                break;
            }
            float frac=float(position-j);
            int next=std::min(limit-1,j+1)%capacity;
            auto at=[&](int c){return ring.getSample(c,j%capacity)*(1-frac)+ring.getSample(c,next)*frac;};
            float l=at(0),r=at(1);
            if(b.getNumChannels()==1)b.addSample(0,i,(l+r)*.5f);
            else{b.addSample(0,i,l);b.addSample(1,i,r);}
            position+=sourceRate/hostRate;
        }
        readPos=std::min(limit,int64_t(position));
        if(active && limit){
            int offset=int(readPos.load()%(end-start));
            cursor=displayStart+offset;
        }
    }
};
