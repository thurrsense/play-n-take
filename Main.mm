#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#include "Bridge.h"
#include "Sources.h"
#ifdef PNT_APP
#include "CaptureEngine.h"
#endif
#include <thread>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/CoreAudio.h>
#include <juce_audio_processors/juce_audio_processors.h>
#include <juce_audio_formats/juce_audio_formats.h>
using namespace juce;

#include "History.h"

struct Recorder {
    History history;
    bool armed=false;
    std::atomic<bool> recordedSignal{false};
    TimeSliceThread disk{"PlayNTake WAV"};
    std::unique_ptr<AudioFormatWriter::ThreadedWriter> writer;
    SpinLock gate;
    std::atomic<int64_t> frames{0};
    std::atomic<float> peak{0};
    std::atomic<bool> dropped{false};

    File file;
    double rate=0;
    bool systemMode=false;
    Recorder(){ disk.startThread(); }
    ~Recorder(){ disarm(); }

    void push(const float* l,const float* r,int n){
        history.append(l,r,n);
        if(writer && frames<600000000){
            const float* data[]={l,r};
            if(writer->write(data,n)) frames+=n;
            else dropped=true;
        }
        float p=0;
        for(int i=0;i<n;++i) p=std::max({p,std::abs(l[i]),std::abs(r[i])});
        if(writer && p>0.f && !recordedSignal)recordedSignal=true;
        holdPeak(p);
    }
    void holdPeak(float value){
        auto old=peak.load(std::memory_order_relaxed);
        while(value>old && !peak.compare_exchange_weak(old,value,std::memory_order_relaxed)){}

    }
    void track(juce::AudioBuffer<float>& b){
        SpinLock::ScopedTryLockType lock(gate);
        if(lock.isLocked() && armed && !systemMode && b.getNumChannels() && b.getNumSamples())
            push(b.getReadPointer(0),b.getReadPointer(b.getNumChannels()>1?1:0),b.getNumSamples());
    }
    Bridge* pipe=nullptr;
    String key;
    std::thread pump;
    std::atomic<bool> done{false};
    String target,sourceName;
    #ifdef PNT_APP
    std::unique_ptr<Bridge> localBuffer;
    std::unique_ptr<Capture> localTap;
    #endif
    bool launch(){
        #ifdef PNT_APP
        // Standalone owns its tap and macOS permission. No helper or shared mapping.
        localBuffer=std::make_unique<Bridge>();
        pipe=localBuffer.get();
        localTap=std::make_unique<Capture>();
        localTap->pipe=pipe;
        if(!localTap->openTap(getpid(),target.toStdString()) || !localTap->start()){
            if(!pipe->state)pipe->state=-1;
        }else pipe->state=1;
        return true;
        #else
        key="/pnt-"+Uuid().toString().substring(0,20);
        int fd=shm_open(key.toRawUTF8(),O_CREAT|O_EXCL|O_RDWR,0600);
        if(fd<0){key.clear();return false;}
        if(ftruncate(fd,sizeof(Bridge))){close(fd);return false;}
        pipe=Bridge::map(fd);
        if(!pipe) return false;
        new(pipe) Bridge;
        auto* config=[NSWorkspaceOpenConfiguration configuration];
        config.activates=NO;
        config.createsNewApplicationInstance=YES;
        auto* args=[NSMutableArray arrayWithObjects:[NSString stringWithUTF8String:key.toRawUTF8()],[@(getpid()) stringValue],nil];
        if(target.isNotEmpty()) [args addObject:[NSString stringWithUTF8String:target.toRawUTF8()]];
        config.arguments=args;
        NSURL* url=[NSURL fileURLWithPath:[@"~/Applications/PlayNTake Capture.app" stringByExpandingTildeInPath]];
        #ifdef TEST_TAKE
        url=[NSURL fileURLWithPath:[NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:@"build/PlayNTake Capture.app"]];
        #endif
        if(![[NSFileManager defaultManager] fileExistsAtPath:url.path]) return false;
        [[NSWorkspace sharedWorkspace] openApplicationAtURL:url configuration:config completionHandler:nil];
        return true;
        #endif
    }
    bool connect(int seconds){
        if(!pipe || pipe->state!=1 || armed || pipe->rate<=0) return false;
        rate=pipe->rate;
        history.reset(rate,seconds);
        {SpinLock::ScopedLockType lock(gate);armed=true;}
        done=false;
        pump=std::thread([this]{
            while(!done){
                unsigned pos=pipe->read.load(),available=pipe->written.load()-pos;
                if(!available){std::this_thread::sleep_for(std::chrono::milliseconds(4));continue;}
                unsigned i=pos%Bridge::size;
                unsigned n=std::min({available,Bridge::size-i,4096u});
                {SpinLock::ScopedLockType lock(gate);push(pipe->left+i,pipe->right+i,n);}
                pipe->read.store(pos+n);
                if(pipe->overflow.exchange(false)) dropped=true;
            }
        });
        return true;
    }
    bool arm(bool mac,double sr,int seconds){
        disarm();
        SpinLock::ScopedLockType lock(gate);
        systemMode=mac; rate=sr; peak=0; dropped=false; frames=0; file=File();
        if(mac) return launch();
        if(rate<=0) return false;
        history.reset(rate,seconds);
        armed=true; return true;
    }
    static File folder(){
        #ifdef TEST_TAKE
        auto dir=File::getCurrentWorkingDirectory().getChildFile("build");
        #else
        auto settings=[[NSUserDefaults alloc] initWithSuiteName:@"audio.playntake.storage"];
        NSString* path=[settings stringForKey:@"folder"];
        if(path.isAbsolutePath)return File(String::fromUTF8(path.UTF8String));
        auto dir=File::getSpecialLocation(File::userMusicDirectory).getChildFile("PlayNTake");
        #endif
        return dir;
    }
    static File newFile(bool favorite=false){
        auto dir=folder();
        if(favorite)dir=dir.getChildFile("Favorites");
        if(dir.createDirectory().failed())return {};
        return dir.getChildFile(Time::getCurrentTime().formatted("Take %Y-%m-%d %H-%M-%S ")+Uuid().toString().substring(0,8)+".wav");
    }
    std::unique_ptr<AudioFormatWriter> createWav(File path,double hz=0){
        if(path==File())return {};
        auto out=path.createOutputStream();
        if(!out) return {};
        auto* wav=WavAudioFormat().createWriterFor(out.get(),hz>0?hz:rate,2,24,{},0);
        if(wav) out.release();
        return std::unique_ptr<AudioFormatWriter>(wav);
    }
    File exportClip(const juce::AudioBuffer<float>& audio,int first,int last){
        if(first<0 || last<=first || last>audio.getNumSamples()) return {};
        auto path=newFile();
        auto wav=createWav(path);
        if(wav && wav->writeFromAudioSampleBuffer(audio,first,last-first) && wav->flush()) return path;
        wav.reset(); path.deleteFile(); return {};
    }
    bool start(){
        if(!armed || writer) return false;
        auto path=newFile();
        auto wav=createWav(path);
        if(!wav) return false;
        auto next=std::make_unique<AudioFormatWriter::ThreadedWriter>(wav.release(),disk,262144);
        SpinLock::ScopedLockType lock(gate);
        frames=0; recordedSignal=false; dropped=false; file=path;
        writer=std::move(next);
        return true;
    }
    void disarm(){
        done=true;
        if(pump.joinable()) pump.join();
        #ifdef PNT_APP
        localTap.reset();
        localBuffer.reset();
        pipe=nullptr;
        #else
        if(pipe){pipe->quit=true;munmap(pipe,sizeof(Bridge));pipe=nullptr;}
        if(key.isNotEmpty()){shm_unlink(key.toRawUTF8());key.clear();}
        #endif
        { SpinLock::ScopedLockType lock(gate); armed=false; }
        stop();
    }
    void stop(){
        std::unique_ptr<AudioFormatWriter::ThreadedWriter> old;
        { SpinLock::ScopedLockType lock(gate); old=std::move(writer); }
        old.reset();
        if(!frames && file.existsAsFile()){ file.deleteFile(); file=File(); }
    }
};

#include "Edits.h"
#include "Audition.h"
struct Plugin : AudioProcessor {
    Audition preview;
    Recorder rec;
    File imported;
    double importRate=0;
    int importFrames=0;
    std::atomic<bool> mac{false};
    std::atomic<int> seconds{0};
    int lastHistory=10;
    std::atomic<double> hostRate{0};
    bool opened=false;
    String error;
    Plugin(): AudioProcessor(BusesProperties().withInput("In",AudioChannelSet::stereo(),true).withOutput("Out",AudioChannelSet::stereo(),true)){}
    bool isBusesLayoutSupported(const BusesLayout& b)const override{
        auto s=b.getMainInputChannelSet();
        return s==b.getMainOutputChannelSet() && (s==AudioChannelSet::mono()||s==AudioChannelSet::stereo());
    }
    void prepareToPlay(double sr,int) override{hostRate=sr;}
    void releaseResources() override{preview.stop();}
    void processBlock(juce::AudioBuffer<float>& b,MidiBuffer&) override{
        rec.track(b);
        // Level only: no history or Mac capture in manual standby.
        if(!mac && seconds==0 && b.getNumSamples() && b.getNumChannels())
            rec.holdPeak(b.getMagnitude(0,b.getNumSamples()));
        if(!isNonRealtime())preview.mix(b,hostRate);
    }
    const String getName()const override{return "PlayNTake";}
    bool acceptsMidi()const override{return false;}
    bool producesMidi()const override{return false;}
    double getTailLengthSeconds()const override{return 0;}
    int getNumPrograms()override{return 1;}
    int getCurrentProgram()override{return 0;}
    void setCurrentProgram(int)override{}
    const String getProgramName(int)override{return {};}
    void changeProgramName(int,const String&)override{}
    void getStateInformation(MemoryBlock& b)override{MemoryOutputStream out(b,false);out.writeBool(mac);out.writeByte((char)seconds.load());out.writeString(rec.target.startsWith("pid-")?"unavailable-reselect":rec.target);out.writeString(rec.sourceName);}
    void setStateInformation(const void* b,int n)override{if(n>0) mac=*(const char*)b!=0;
        int v=n>1?((const char*)b)[1]:0;
        seconds=(v==5||v==10||v==15||v==30)?v:0;
        if(n>2){MemoryInputStream in((const char*)b+2,n-2,false);rec.target=in.readString();rec.sourceName=in.readString();}
        else{rec.target.clear();rec.sourceName.clear();}
    }
    bool hasEditor()const override{return true;}
    AudioProcessorEditor* createEditor()override;
};

#ifndef CLASSIC_SKIN
#include "Skin.h"
#else
#include "Classic.h"
#endif
#include "Harmony.h"
#include "MidiExport.h"
struct Panel : AudioProcessorEditor, Timer, FileDragAndDropTarget {
    #ifdef PNT_APP
    static constexpr auto silenceHint="No signal. Play audio in another app and allow PlayNTake in macOS Settings.";
    static constexpr auto permissionHint="Check system audio permission for PlayNTake and retry.";
    #else
    static constexpr auto silenceHint="No signal. Play audio outside Live and allow PlayNTake Capture in Settings.";
    static constexpr auto permissionHint="Check PlayNTake Capture permission and retry";
    #endif
    Plugin& p;
    Recorder& r;
    Skin skin;
    TextButton loop{"Loop"},slices{"Smart Slice"};
    bool overFile=false;
    #include "EditorTools.h"
    File outgoingWav,lastSaved;
    std::future<File> favoriteJob;
    File finderTarget()const{
        if(manual && currentFile().existsAsFile())return currentFile();
        if(lastSaved.existsAsFile())return lastSaved;
        return Recorder::folder();
    }
    void saveFavorite(){
        if(!editable() || selecting || hi<=lo || favoriteJob.valid())return;
        auto range=sourceRange(lo,hi);
        auto path=manual?currentFile():File();
        edits::Buffer copy;
        if(!manual){
            copy.setSize(view.getNumChannels(),range.getLength());
            for(int c=0;c<copy.getNumChannels();++c)copy.copyFrom(c,0,view,c,range.getStart(),range.getLength());
            range={0,range.getLength()};
        }
        p.error.clear();
        favoriteJob=std::async(std::launch::async,[audio=std::move(copy),path,range,rate=currentRate(),
            trim=cut.getToggleState(),flip=reverse.getToggleState()](){
            Recorder encoder;encoder.rate=rate;
            edits::Clip clip{audio,0,0,{}};
            if(path!=File() && (!clip.open(path) || range.getEnd()>clip.last))return File();
            clip.first=range.getStart();clip.last=range.getEnd();
            return clip.render(encoder,trim,flip,true);
        });
    }
    void pollFavorite(){
        if(!favoriteJob.valid() || favoriteJob.wait_for(std::chrono::seconds(0))!=std::future_status::ready)return;
        auto file=favoriteJob.get();
        if(file.existsAsFile()){lastSaved=file;savedUntil=Time::getMillisecondCounter()+1800;}
        else p.error="Could not save favorite. Check the folder or Auto Trim.";
    }
    // Selection and viewport are in display order. Convert half-open ranges
    // only where we read the original (always forward) file or buffer.
    Range<int> sourceRange(int a,int b)const{
        return reverse.getToggleState()?Range<int>(total()-b,total()-a):Range<int>(a,b);
    }
    void flipTimeline(){
        if(!editable()){reverse.setToggleState(false,dontSendNotification);return;}
        bool restart=p.preview.active.load();
        p.preview.stop();
        if(!manual)frozen=true;
        const int n=total(),oldLo=lo;
        lo=n-hi;hi=n-oldLo;
        left=n-left-span;
        // The viewport still covers the same source samples, even if a
        // background waveform read is pending.
        std::reverse(std::begin(peaks),std::end(peaks));
        refreshMarks();
        ++revision;
        std::reverse(music.frames.begin(),music.frames.end());
        if(restart)toggleListen();
        updateListenButton();repaint();
    }
    std::vector<int> marks;
    File currentFile()const{return p.imported==File()?r.file:p.imported;}
    double currentRate()const{return p.imported==File()?r.rate:p.importRate;}
    bool isInterestedInFileDrag(const StringArray& files)override{
        return !r.writer && !pending && files.size()==1 && File(files[0])!=outgoingWav && File(files[0]).hasFileExtension("wav;aif;aiff;mp3");
    }
    void fileDragEnter(const StringArray& files,int,int)override{overFile=isInterestedInFileDrag(files);repaint();}
    void fileDragExit(const StringArray&)override{overFile=false;repaint();}
    void filesDropped(const StringArray& files,int,int)override{
        overFile=false;repaint();
        if(!isInterestedInFileDrag(files))return;
        File path(files[0]);
        auto reader=edits::openAudio(path);
        if(!reader || reader->lengthInSamples<=0 || reader->lengthInSamples>INT_MAX ||
           !reader->numChannels || reader->numChannels>2 || reader->sampleRate<=0){
            p.error="Cannot open this file. Use mono or stereo WAV, AIFF or MP3.";return;
        }
        undoStack.clear();
        p.error.clear();
        reverse.setToggleState(false,dontSendNotification);
        p.imported=path;p.importRate=reader->sampleRate;p.importFrames=int(reader->lengthInSamples);
        manual=true;frozen=false;
        fullView();timerCallback();
    }
    void refreshMarks(){
        marks.clear();
        if(slices.getToggleState() && editable() && (!manual || !waveTask.valid()))
            marks=edits::attacks(peaks,540,span,currentRate());
    }
    void pickSlice(int pixel){
        auto next=std::upper_bound(marks.begin(),marks.end(),pixel);
        int a=next==marks.begin()?0:*(next-1);
        int b=next==marks.end()?540:*next;
        p.preview.stop();
        lo=sampleAt(wave.getX()+a);hi=sampleAt(wave.getX()+b);
        selected=hi>lo;selecting=false;
        ++revision;music={};updateListenButton();repaint();
    }

    TextButton cut{"Auto Trim"},reverse{"Reverse"};
    Rectangle<int> midiDrop{657,273,129,40};
    void chooseSource(){
        auto list=audioSources(getpid());
        PopupMenu options;
        options.addItem(1,"Mac / all except host",true,r.target.isEmpty() && p.mac);
        options.addSectionHeader("Audio applications");
        int id=2;
        for(auto& item:list)
            options.addItem(id++,String::fromUTF8(item.label.c_str()),true,p.mac && r.target==String::fromUTF8(item.id.c_str()));
        auto outputs=stereoOutputs();
        if(!outputs.empty())options.addSectionHeader("Stereo outputs / except host");
        for(auto& item:outputs){
            options.addItem(id++,String::fromUTF8(item.label.c_str()),true,p.mac && r.target==String::fromUTF8(item.id.c_str()));
            list.push_back(item);
        }
        options.showMenuAsync(PopupMenu::Options().withTargetComponent(&mac),
            [safe=Component::SafePointer<Panel>(this),list](int choice){
                if(!safe || choice<1 || safe->r.writer || safe->pending)return;
                auto& rec=safe->r;
                rec.target=choice==1?String():String::fromUTF8(list.at(choice-2).id.c_str());
                rec.sourceName=choice==1?String():String::fromUTF8(list.at(choice-2).label.c_str());
                safe->p.mac=true;safe->reset(safe->p.seconds>0);
            });
    }

    harmony::Result music;
    std::future<harmony::Result> scan;
    uint64_t revision=1,requested=0;
    int tick=0,hover=-1;
    #ifndef CLASSIC_SKIN
    static constexpr int timelineY=422;
    #else
    static constexpr int timelineY=393;
    #endif
    Rectangle<int> timeline{246,timelineY,540,29};
    void updateMusic(){
        if(scan.valid()){
            if(scan.wait_for(std::chrono::seconds(0))!=std::future_status::ready) return;
            auto next=scan.get();
            if(requested==revision) music=std::move(next);
        }
        if(selecting || pending || hi<=lo || (!manual && !r.armed)) return;
        if(requested==revision && (manual || frozen || ++tick<10)) return;
        requested=revision; tick=0;
        auto range=sourceRange(lo,hi);
        juce::AudioBuffer<float> segment;
        if(!manual){
            segment.setSize(2,hi-lo);
            for(int c=0;c<2;++c)segment.copyFrom(c,0,view,c,range.getStart(),hi-lo);
        }
        scan=std::async(std::launch::async,[audio=std::move(segment),first=range.getStart(),last=range.getEnd(),flipped=reverse.getToggleState(),sr=currentRate(),file=manual?currentFile():File()]{
            auto result=harmony::Analyzer().run(audio,sr,file,first,last);
            if(flipped)std::reverse(result.frames.begin(),result.frames.end());
            return result;
        });
    }
    void mouseMove(const MouseEvent& e)override{
        hover=timeline.contains(e.getPosition())?e.x-timeline.getX():-1;
        repaint();
    }
    void mouseExit(const MouseEvent&)override{hover=-1;repaint();}
    void drawMusic(Graphics& g){
        auto& frames=music.frames;
        int n=int(frames.size()),idx=n-1;
        if(hover>=0 && n) idx=hover*n/540;
        else while(idx>0 && frames[idx].notes.isEmpty()) --idx;
        auto slot=[&](int x,int w,String title,String value){
            skin.legend(g,title,x,362,w);
            g.setFont(skin.ui(25));
            g.setColour(value.isEmpty()?Colour(0xff777782):skin.ice);
            g.drawFittedText(value.isEmpty()?"--":value,x,timelineY-42,w,32,Justification::centredLeft,1);
        };
        slot(246,177,"NOTES",n?frames[idx].notes:String());
        slot(445,85,"CHORD",n?frames[idx].chord:String());
        slot(554,131,"KEY",music.key);
        slot(707,79,"BPM",music.bpm?String(music.bpm):String());
        g.setColour(skin.ink);g.fillRoundedRectangle(timeline.toFloat(),4);
        if(!n){
            skin.label(g,scan.valid()?"ANALYZING...":"PITCH ANALYSIS",Colour(0xffb49ec3),246,timelineY,540,29,13);
            return;
        }
        for(int i=0;i<n;++i){
            int x=246+i*540/n,w=(i+1)*540/n-i*540/n;
            int h=jlimit(2,16,int(16*std::sqrt(frames[i].peak)));
            g.setColour(frames[i].root<0?Colour(0xff9178a9):skin.cyan.interpolatedWith(Colour(0xffaf93d6),frames[i].root/11.f).withAlpha(.85f));
            g.fillRect(x,timelineY+14-h/2,std::max(1,w-1),h);
        }
        int x=246+(2*idx+1)*270/n;
        g.setColour(Colours::white);g.fillRect(x,timelineY,2,29);
        if(hover>=0){
            int left=jlimit(246,714,x-36);
            g.setColour(skin.ink);g.fillRoundedRectangle(left,timelineY+2,72,25,4);
            skin.label(g,String(music.duration*(idx+.5)/n,2)+" s",skin.ice,left,timelineY+2,72,25,14);
        }
    }

    float level=0;
    void animate(float amplitude,float dt){
        const auto target=amplitude<.001f?0.f:std::sqrt(jlimit(0.f,1.f,amplitude));
        #ifndef CLASSIC_SKIN
        skin.beat=std::min(1.f,skin.beat+dt*2.15f);
        if(target>.13f && target>level*1.16f && skin.beat>.36f)skin.beat=0;
        skin.kick=skin.beat<1?std::exp(-4.3f*skin.beat)*std::min(1.f,target*1.6f):0;
        float scale=1.f+.113f*skin.kick;
        record.setTransform(AffineTransform::scale(scale,scale,110,171));
        #endif
        level=std::max(target,level*std::exp(-dt*5.f));
        const auto brightness=std::min(1.f,level*1.65f);
        skin.energy+=(brightness-skin.energy)*(1-std::exp(-dt*(brightness>skin.energy?18.f:3.f)));
        if(skin.energy<.001f && target==0){skin.energy=level=0;return;}
        skin.phase=std::fmod(skin.phase+dt*(.31f+.22f*level),1.f);
    }
    struct Lights : Timer {
        Panel& panel;
        double last=Time::getMillisecondCounterHiRes();
        explicit Lights(Panel& owner):panel(owner){}
        void timerCallback()override{
            auto now=Time::getMillisecondCounterHiRes();
            float dt=float(std::min(.1,(now-last)*.001));last=now;
            auto was=panel.skin.energy;
            panel.animate(panel.r.peak.exchange(0),dt);
            if(panel.p.preview.active)panel.repaint(panel.wave);
            if(was>0 || panel.skin.energy>0) panel.repaint(0,0,220,502);
        }
    } lights{*this};
    bool pending=false;
    ~Panel() override{p.preview.stop();lights.stopTimer();if(pending) r.disarm();setLookAndFeel(nullptr);}
    TextButton track{"Track"},mac{"Mac"},record,live{"Resume"},power;
    ComboBox length;
    TooltipWindow hints{this,400};
    Rectangle<int> wave{246,101,540,132}, drop{520,273,129,40};
    juce::AudioBuffer<float> view;
    bool frozen=false,selecting=false,dragging=false,manual=false;
    int anchor=0,lo=0,hi=0;
    int64_t shown=-1;
    float peaks[540]{};

    Panel(Plugin& owner):AudioProcessorEditor(owner),p(owner),r(p.rec){
        setSize(812,502);
        setWantsKeyboardFocus(true);
        setupTools();
        loop.setBounds(296,457,66,30);slices.setBounds(368,457,111,30);
        loop.setTooltip("Repeat playback of this selection");
        slices.setTooltip("Select between attacks / Shift-drag for manual selection");
        loop.onClick=[this]{
            if(p.preview.active){p.preview.stop();if(loop.getToggleState())toggleListen();}
            else if(loop.getToggleState())toggleListen();
        };
        slices.onClick=[this]{
            if(!manual && slices.getToggleState())frozen=true;
            refreshMarks();repaint();
        };
        addAndMakeVisible(listen);
        listen.setName("transport");
        listen.setBounds(246,457,44,30);
        listen.onClick=[this]{toggleListen();};
        listen.setWantsKeyboardFocus(false);
        setLookAndFeel(&skin);
        record.setName("core");
        mac.setName("macInput");track.setName("trackInput");power.setName("power");
        mac.setTooltip("Choose Mac audio, an app or a stereo output");
        track.setTooltip("Track  /  Audio at this insert");
        power.setColour(TextButton::buttonColourId,Colour(0xff694075));
        live.setColour(TextButton::buttonColourId,Colour(0xff694075));
        length.setColour(ComboBox::backgroundColourId,skin.ink);
        length.setColour(ComboBox::arrowColourId,skin.cyan);
        length.setColour(ComboBox::outlineColourId,Colour(0xff4b4658));
        for(auto* b:{&track,&mac,&record,&live,&power}) addAndMakeVisible(b);
        track.setBounds(246,41,88,36); mac.setBounds(338,41,88,36);
        length.setBounds(479,41,120,36); power.setBounds(664,41,122,36);
        live.setBounds(690,244,96,24); record.setBounds(66,127,88,88);
        addAndMakeVisible(length);
        cut.setBounds(246,273,129,40);reverse.setBounds(383,273,129,40);
        for(auto* b:{&cut,&reverse,&loop,&slices}){
            addAndMakeVisible(b);b->setClickingTogglesState(true);
            b->setColour(TextButton::buttonColourId,Colour(0xff393145));
            b->setColour(TextButton::buttonOnColourId,skin.cyan);
        }
        cut.setTooltip("Trim quiet edges on WAV export");
        reverse.setTooltip("Flip the whole waveform and keep the same audio selected");
        reverse.onClick=[this]{remember(true,false);flipTimeline();};
        cut.onClick=[this]{remember(false,true);};
        for(int n:{0,5,10,15,30}) length.addItem(String(n)+" s",n+1);
        length.setSelectedId(p.seconds+1,dontSendNotification);
        length.onChange=[this]{setHistory(length.getSelectedId()-1);};
        #ifdef PNT_APP
        track.setName("pin");
        track.setButtonText("Pin");
        track.setTooltip("Keep this window above other windows");
        track.setClickingTogglesState(true);
        track.onClick=[this]{getTopLevelComponent()->setAlwaysOnTop(track.getToggleState());};
        #else
        track.onClick=[this]{p.mac=false;reset(p.seconds>0);};
        #endif
        mac.onClick=[this]{chooseSource();};
        power.onClick=[this]{
            if(r.writer || pending)return;
            setHistory((r.armed || r.pipe)?0:(p.seconds>0?p.seconds.load():p.lastHistory));
        };
        live.onClick=[this]{clearTools();p.preview.stop();selected=false;left=span=0;++revision;music={};frozen=manual=false; shown=-1; timerCallback();};
        record.onClick=[this]{
            clearTools();
            p.preview.stop();selected=false;left=span=0;shown=-1;
            ++revision;music={};
            p.error.clear();
            if(pending){pending=false;reset(false);return;}
            if(r.writer){
                if(p.seconds==0) r.disarm(); else r.stop();
                manual=r.frames>0;
                if(manual)fullView();
                if(!manual) p.error="No audio received";
                else if(r.systemMode && !r.recordedSignal)p.error=silenceHint;
            } else if(p.seconds==0){
                pending=true;
                reset(true);
                return;
            } else if(r.start()) frozen=manual=false;
            else p.error="Check save folder permissions";
            timerCallback();
        };
        manual=p.imported!=File() || (!r.writer && r.frames>0);
        if(manual)fullView();
        if(!p.opened && !p.mac && p.seconds>0) reset(true);
        p.opened=true;
        r.peak=0; lights.startTimerHz(30);
        startTimerHz(12); timerCallback();
    }
    void setHistory(int seconds){
        if(p.seconds>0)p.lastHistory=p.seconds.load();
        if(seconds>0)p.lastHistory=seconds;
        p.seconds=seconds;
        length.setSelectedId(seconds+1,dontSendNotification);
        reset(seconds>0);
    }
    void clearTools(){
        undoStack.clear();
        reverse.setToggleState(false,dontSendNotification);
        p.imported=File();marks.clear();
        slices.setToggleState(false,dontSendNotification);
        loop.setToggleState(false,dontSendNotification);
    }
    void reset(bool enable){
        clearTools();
        p.preview.stop();selected=false;span=left=0;
        ++revision;music={};
        frozen=manual=selecting=false; shown=-1; lo=hi=0;
        view.setSize(0,0); p.error.clear();
        if(!enable) r.disarm();
        else if(!r.arm(p.mac,p.hostRate,std::max(5,p.seconds.load()))){
            r.disarm();
            pending=false;
            p.error=p.mac?"Check system audio permission, then retry":"Start the audio engine, then retry";
        }
        timerCallback();
    }
    void timerCallback()override{
        pollFavorite();
        favorite.setEnabled(editable() && !selecting && !favoriteJob.valid());
        favorite.setButtonText(favoriteJob.valid()?"Saving":savedUntil && int32(savedUntil-Time::getMillisecondCounter())>0?"Saved":"Favorite");
        if(r.pipe && !r.armed) r.connect(std::max(5,p.seconds.load()));
        if(!r.writer && r.pipe && r.pipe->state<0){
            pending=false;
            p.error=r.pipe->state==-3?"Source unavailable. Check the app or device and select it again.":permissionHint;
            r.disarm();
        }
        if(pending && r.armed){
            pending=false;
            if(!r.start()){r.disarm();p.error="Check save folder permissions";}
        }
        bool running=bool(r.writer);
        if(!running && r.armed && !r.systemMode && p.hostRate>0 && r.rate!=p.hostRate){
            reset(true); return;
        }
        if(!manual && !frozen && r.armed && shown!=r.history.end){
            shown=r.history.end;
            if(r.history.copy(view)){
                left=lo=0;hi=span=view.getNumSamples();redrawWave();
            } else hi=span=0;
        }
        updatePeaks();
        loop.setEnabled(editable());slices.setEnabled(editable());reverse.setEnabled(editable());
        updateListenButton();
        if(p.preview.failed.exchange(false))p.error="Could not read preview audio";
        for(auto* b:{&track,&mac,&power}) b->setEnabled(!running && !pending);
        #ifdef PNT_APP
        track.setEnabled(true);
        #endif
        length.setEnabled(!running && !pending);
        record.setEnabled(r.armed || p.seconds==0);
        live.setVisible(p.seconds>0 && (frozen || manual));
        bool starting=r.pipe && !r.armed && !pending;
        power.setButtonText(starting?"Starting":p.seconds==0?"Manual":r.armed?"Disable":"Enable");
        if(running || pending)power.setTooltip("Stop recording before changing background capture");
        else if(starting)power.setTooltip("Cancel background capture");
        else if(r.armed)power.setTooltip("Stop buffering and switch to manual recording");
        else power.setTooltip("Enable background capture / "+String(p.seconds>0?p.seconds.load():p.lastHistory)+" s");
        auto active=skin.cyan,off=Colour(0xff392a49);
        track.setColour(TextButton::buttonColourId,p.mac?off:active);
        mac.setColour(TextButton::buttonColourId,p.mac?active:off);
        record.setButtonText(pending?"Cancel":running?"Stop":"Record");
        record.setColour(TextButton::buttonColourId,Colour(running?0xffde2556:0xff892e72));
        updateMusic();
        if(running && r.frames>=600000000){record.onClick();return;}
        repaint();
    }
    void paint(Graphics& g)override{
        auto mint=skin.cyan,dark=skin.ink;
        skin.chassis(g,level);
        drawMusic(g);
        auto caption=[&](String text,int x){
            skin.legend(g,text,x,18,180);
        };
        caption(p.mac && r.sourceName.isNotEmpty()?r.sourceName:"INPUT",246); caption("HISTORY",479); caption("CAPTURE",664);

        g.setColour(Colour(0xff393941));g.fillRoundedRectangle(238,92,556,150,8);
        g.setColour(Colour(0xff101116));g.fillRoundedRectangle(239,93,554,148,7);
        g.setColour(Colour(0xff212129));
        for(int i=0;i<=540;i+=27) g.drawVerticalLine(wave.getX()+i,101,233);
        for(int i=0;i<=132;i+=22) g.drawHorizontalLine(101+i,246,786);
        int n=total();
        if(n){
            int a=jlimit(0,540,column(lo)),b=jlimit(0,540,column(hi));
            if(selected){
                g.setColour(mint.withAlpha(.16f));g.fillRect(wave.getX()+a,wave.getY(),b-a,wave.getHeight());
                g.setColour(skin.pink);
                for(int x:{a,b}) g.fillRect(wave.getX()+x-1,wave.getY(),2,wave.getHeight());
            }
            for(int i=0;i<540;++i){
                g.setColour(i>=a && i<b?mint:Colour(0xff716884));
                float h=jlimit(1.f,64.f,peaks[i]*64);
                g.drawVerticalLine(wave.getX()+i,167-h,167);
                g.setOpacity(.63f);g.drawVerticalLine(wave.getX()+i,167,167+h);
            }
        }
        for(int mark:marks){
            g.setColour(skin.pink.withAlpha(.76f));g.fillRect(wave.getX()+mark,101,1,132);
            g.fillRect(wave.getX()+mark-2,101,5,4);
        }
        if(overFile || !n){
            if(overFile){g.setColour(dark.withAlpha(.9f));g.fillRect(wave);}
            g.setColour(skin.ice);g.setFont(skin.ui(17));g.drawText(overFile?"Drop to open":"Drop WAV, AIFF or MP3 here",246,143,540,48,Justification::centred);
        }
        int playhead=p.preview.cursor;
        if(playhead>=left && playhead<left+span){
            g.setColour(Colours::white);g.fillRect(wave.getX()+column(playhead),101,2,132);
        }
        g.setFont(skin.mono(13));g.setColour(mint);
        String status=selected?"SLICE":p.imported!=File()?"FILE":manual?"TAKE":!r.armed?"OFF":frozen?"SELECTION":"LIVE";
        if((manual||r.armed) && currentRate()>0)status+="   "+String((hi-lo)/currentRate(),3)+" s";
        if(span && span<n)status+="    "+String(double(n)/span,1)+"x";
        if(r.writer) status+="      REC   "+String(r.frames.load()/r.rate,1)+" s";
        g.drawText(status,246,239,330,28,Justification::centredLeft);
        bool ready=manual || (p.seconds>0 && hi>lo);
        skin.exportKey(g,drop,skin.pink,"Drag WAV",ready,drop.contains(getMouseXYRelative()));
        bool hasMidi=std::any_of(music.frames.begin(),music.frames.end(),[](auto& f){return !f.midi.empty();});
        skin.exportKey(g,midiDrop,mint,"Drag MIDI",hasMidi,midiDrop.contains(getMouseXYRelative()));
        String msg=!r.armed?"Press Enable to start buffering":frozen?"Drag the highlighted audio to Live. Resume returns to the latest audio.":"Drag across the waveform to select audio";
        if(p.seconds==0) msg=r.writer?"Recording  /  Press Stop to export":"History off  /  Press Record to start";
        if(editable()) msg=selected?"F to zoom    /    Esc to deselect    /    Space to listen":"Drag to select   /   Pinch or scroll to zoom   /   Space to listen";
        auto hint=slices.getToggleState()?(marks.empty()?String("No attacks"):String(marks.size())+" attacks"):p.imported.getFileName();
        g.setColour(Colour(0xffaaaab8));g.setFont(skin.mono(12));g.drawText(hint,486,457,96,30,Justification::centredRight);
        if(r.pipe && !manual){
            if(r.pipe->state==-3)msg="Source unavailable. Check the app or device and select it again.";
            else if(r.pipe->state<0) msg=permissionHint;
            else if(!r.armed) msg="Starting capture... Allow system audio access in macOS.";
            else if(!n || *std::max_element(peaks,peaks+540)==0)
                msg=silenceHint;
        }
        if(r.dropped) msg="Warning  /  missing audio blocks";
        if(p.error.isNotEmpty()) msg=p.error;
        g.setFont(skin.ui(14));g.drawText(msg,246,316,540,32,Justification::centredLeft);
    }
    int left=0,span=0;
    bool selected=false;
    TextButton listen{"Play"};
    int total()const{return p.imported!=File()?p.importFrames:manual?int(r.frames.load()):view.getNumSamples();}
    int sampleAt(int x)const{
        return left+int(int64_t(jlimit(0,540,x-wave.getX()))*span/540);
    }
    int column(int sample)const{
        return int(540LL*(sample-left)/std::max(span,1));
    }
    struct Peaks{std::array<float,540> values{};bool ok=true;};
    std::future<Peaks> waveTask;
    int waveRevision=0,waveJob=-1;
    void updatePeaks(){
        if(waveTask.valid()){
            if(waveTask.wait_for(std::chrono::seconds(0))!=std::future_status::ready)return;
            auto next=waveTask.get();
            if(manual && waveJob==waveRevision){
                if(!next.ok)p.error="Could not read the recorded WAV";
                if(reverse.getToggleState())std::reverse(next.values.begin(),next.values.end());
                std::copy(next.values.begin(),next.values.end(),peaks);refreshMarks();
            }
        }
        if(!manual || waveJob==waveRevision || span<=0)return;
        waveJob=waveRevision;
        waveTask=std::async(std::launch::async,[path=currentFile(),begin=sourceRange(left,left+span).getStart(),count=span]{
            Peaks result;
            edits::Buffer blank,block(2,8192);
            edits::Clip clip{blank,0,0,{}};
            if(!clip.open(path)){result.ok=false;return result;}
            for(int i=0;i<540;i++){
                int a=begin+int(int64_t(i)*count/540);
                int b=std::max(a+1,begin+int(int64_t(i+1)*count/540));
                // Bound the overview cost for hour-long recordings.
                int step=std::max(8192,(b-a)/4);
                for(int pos=a;pos<b;pos+=step){
                    int len=std::min(8192,b-pos);
                    if(!clip.read(block,pos,len)){result.ok=false;return result;}
                    result.values[i]=std::max(result.values[i],block.getMagnitude(0,len));
                }
            }
            return result;
        });
    }
    void redrawWave(){
        ++waveRevision;
        if(manual){marks.clear();updatePeaks();return;}
        if(!span)return;
        int begin=sourceRange(left,left+span).getStart();
        for(int i=0;i<540;++i){
            int a=begin+int(int64_t(i)*span/540),b=begin+int(int64_t(i+1)*span/540);
            peaks[reverse.getToggleState()?539-i:i]=view.getMagnitude(a,std::max(1,b-a));
        }
        refreshMarks();
    }
    void fullView(){
        p.preview.stop();
        ++revision;music={};selected=selecting=false;
        left=lo=0;hi=span=total();
        if(manual)std::fill_n(peaks,540,0.f);
        updateListenButton();
        redrawWave();
    }
    bool editable()const{return !pending && !r.writer && (manual || p.seconds>0) && total()>0;}
    void updateListenButton(){
        const bool playing=p.preview.active.load();
        listen.setButtonText(playing?"Stop":"Play");
        listen.setTooltip(playing?"Stop preview / Space":"Play selection / Space");
        listen.setEnabled(playing || (editable() && !selecting && hi>lo));
    }
    void toggleListen(){
        if(p.preview.active){p.preview.stop();updateListenButton();return;}
        if(!editable() || selecting || hi<=lo)return;
        if(!manual)frozen=true;
        p.error.clear();
        auto range=sourceRange(lo,hi);
        p.preview.play(view,manual?currentFile():File(),range.getStart(),range.getEnd(),currentRate(),
                       cut.getToggleState(),reverse.getToggleState(),loop.getToggleState(),lo);
        updateListenButton();
    }
    struct Edit {
        int lo,hi,left,span;
        bool selected,reversed,trim;
    };
    std::vector<Edit> undoStack;
    void remember(bool flipped=false,bool trimmed=false){
        if(!editable())return;
        if(!manual)frozen=true;
        if(undoStack.size()>=64)undoStack.erase(undoStack.begin());
        undoStack.push_back({lo,hi,left,span,selected,reverse.getToggleState()!=flipped,cut.getToggleState()!=trimmed});
    }
    void selectAll(bool highlight){
        p.preview.stop();
        selected=highlight;lo=0;hi=total();
        ++revision;music={};updateListenButton();repaint();
    }
    bool undoEdit(){
        if(!editable() || undoStack.empty() || selecting)return false;
        auto prev=undoStack.back();undoStack.pop_back();
        p.preview.stop();
        lo=prev.lo;hi=prev.hi;left=prev.left;span=prev.span;selected=prev.selected;
        reverse.setToggleState(prev.reversed,dontSendNotification);
        cut.setToggleState(prev.trim,dontSendNotification);
        ++revision;music={};redrawWave();updateListenButton();repaint();
        return true;
    }
    bool keyPressed(const KeyPress& key)override{
        if(!editable() || selecting)return false;
        auto mods=key.getModifiers().withoutMouseButtons().getRawFlags();
        if(mods==ModifierKeys::commandModifier){
            if(key.isKeyCode('Z'))return undoEdit();
            if(!key.isKeyCode('A'))return false;
            remember();selectAll(true);return true;
        }
        if(mods!=0)return false;
        if(key.isKeyCode(KeyPress::escapeKey) && selected){
            remember();selectAll(false);return true;
        }
        if(key.isKeyCode('F') && selected && hi>lo){
            if(left!=lo || span!=hi-lo){
                remember();left=lo;span=hi-lo;redrawWave();repaint();
            }
            return true;
        }
        if(key.getKeyCode()==KeyPress::spaceKey && editable()){toggleListen();return true;}
        return false;
    }
    void zoom(int x,float amount,float pan){
        if(!editable() || span<=0)return;
        int n=total(),pixel=jlimit(0,540,x-wave.getX());
        int width=jlimit(std::min(n,128),n,int(std::round(span*std::exp2(-jlimit(-1.5,1.5,double(amount))))));
        int64_t origin=sampleAt(x)-int64_t(pixel)*width/540-std::llround(width*double(pan));
        int newLeft=int(jlimit<int64_t>(0,n-width,origin));
        if(width==span && newLeft==left)return;
        if(!manual)frozen=true;
        left=newLeft;span=width;redrawWave();repaint();
    }
    void mouseMagnify(const MouseEvent& e,float factor)override{
        if(wave.contains(e.getPosition()) && std::isfinite(factor) && factor>0 && factor!=1)
            zoom(e.x,std::log2(factor),0);
    }
    void mouseWheelMove(const MouseEvent& e,const MouseWheelDetails& d)override{
        if(!wave.contains(e.getPosition()))return;
        if(e.mods.isShiftDown())zoom(e.x,0,d.deltaX+d.deltaY);
        else if(std::abs(d.deltaX)>std::abs(d.deltaY))zoom(e.x,0,d.deltaX);
        else zoom(e.x,d.deltaY*3,0);
    }
    void mouseDoubleClick(const MouseEvent& e)override{
        if(!editable() || !wave.contains(e.getPosition()))return;
        remember();fullView();repaint();
    }
    void mouseDown(const MouseEvent& e)override{
        dragging=selecting=false;
        if(!editable() || !wave.contains(e.getPosition()))return;
        grabKeyboardFocus();
        if(e.mods.isPopupMenu()){toggleListen();return;}
        if(e.getNumberOfClicks()>1)return;
        if(!manual)frozen=true;
        p.error.clear();
        anchor=sampleAt(e.x);
        int x=e.x-wave.getX();
        if(selected && !e.mods.isShiftDown() && std::abs(x-column(lo))<=5)anchor=hi;
        else if(selected && !e.mods.isShiftDown() && std::abs(x-column(hi))<=5)anchor=lo;
        else if(selected && anchor>=lo && anchor<hi && !e.mods.isShiftDown())return;
        else if(!e.mods.isShiftDown() && !marks.empty()){remember();pickSlice(x);return;}
        selectionChanged=false;
        p.preview.stop();
        ++revision;music={};selecting=true;updateListenButton();
        repaint();
    }
    bool selectionChanged=false;
    void mouseUp(const MouseEvent&)override{dragging=selecting=false;updateListenButton();repaint();}
    void mouseDrag(const MouseEvent& e)override{
        if(e.mods.isPopupMenu() || dragging || e.getDistanceFromDragStart()<4) return;
        if(selecting){
            int end=sampleAt(e.x);
            if(end==anchor)return;
            if(!selectionChanged){remember();selectionChanged=true;}
            selected=true;lo=std::min(anchor,end);hi=std::max(anchor,end);
            repaint();return;
        }
        auto start=e.getMouseDownPosition();
        if(midiDrop.contains(start)){
            dragging=true;
            auto path=writeNotes(music);
            if(!path.existsAsFile()) p.error="No detected notes to export";
            else if(!DragAndDropContainer::performExternalDragDropOfFiles({path.getFullPathName()},false,this,[safe=Component::SafePointer<Panel>(this)]{if(safe)safe->dragging=false;}))
                p.error="Could not drag MIDI";
            else p.error.clear();
            return;
        }
        if(!drop.contains(start) && !(selected && wave.contains(start))) return;
        if(hi<=lo || (!manual && p.seconds==0))return;
        p.error.clear();
        // Only hand off to macOS once the pointer leaves the editor.
        if(getLocalBounds().contains(e.getPosition()))return;
        dragging=true;
        auto range=sourceRange(lo,hi);
        File file;
        edits::Clip clip{view,0,0,{}};
        if(!manual || (clip.open(currentFile()) && range.getEnd()<=clip.last)){
            clip.first=range.getStart();clip.last=range.getEnd();
            file=clip.render(r,cut.getToggleState(),reverse.getToggleState());
        }
        if(file.existsAsFile())lastSaved=file;
        outgoingWav=file;
        auto finish=[safe=Component::SafePointer<Panel>(this),file]{
            // JUCE delivers filesDropped asynchronously after a native drop.
            MessageManager::callAsync([safe,file]{
                if(safe && safe->outgoingWav==file){safe->outgoingWav=File();safe->dragging=false;}
            });
        };
        if(!file.existsAsFile() || !DragAndDropContainer::performExternalDragDropOfFiles({file.getFullPathName()},false,this,finish)){
            finish();
            p.error="Could not drag WAV. Check the save folder.";
        }
    }
};
AudioProcessorEditor* Plugin::createEditor(){return new Panel(*this);}
AudioProcessor* JUCE_CALLTYPE createPluginFilter(){return new Plugin();}
