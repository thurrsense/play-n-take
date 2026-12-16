#include "CaptureEngine.h"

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
