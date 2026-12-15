#pragma once
#include <atomic>
#include <sys/mman.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <new>
struct Bridge {
    static constexpr unsigned size=262144;
    std::atomic<unsigned> read{0},written{0};
    std::atomic<int> state{0}; // 0 starting, 1 running, negative on failure
    std::atomic<bool> quit{false},overflow{false};
    double rate=0;
    float left[size],right[size];
    void push(const float* l,const float* r,unsigned n){
        unsigned pos=written.load();
        if(n>size-(pos-read.load())){overflow=true;return;}
        for(unsigned i=0;i<n;++i){
            unsigned j=(pos+i)%size;
            left[j]=l[i]; right[j]=r[i];
        }
        written.store(pos+n);
    }
    static Bridge* map(int fd){
        if(fd<0) return nullptr;
        auto* p=mmap(nullptr,sizeof(Bridge),PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
        close(fd);
        return p==MAP_FAILED?nullptr:static_cast<Bridge*>(p);
    }
};
