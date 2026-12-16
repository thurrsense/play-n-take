#import <Carbon/Carbon.h>
#include <juce_audio_devices/juce_audio_devices.h>
#include <juce_gui_extra/juce_gui_extra.h>
#include "Main.mm"

struct PlayerWindow final : DocumentWindow {
    PlayerWindow(Plugin& host):DocumentWindow("PlayNTake",Colours::black,closeButton){
        setUsingNativeTitleBar(true);
        setContentOwned(new Panel(host),true);
        centreWithSize(getWidth(),getHeight());
    }
    void closeButtonPressed()override{setVisible(false);}
    void show(){
        [NSApp activateIgnoringOtherApps:YES];
        setVisible(true);toFront(true);getContentComponent()->grabKeyboardFocus();
    }
};

struct DesktopApp final : JUCEApplication,AudioIODeviceCallback {
    struct Tray final : SystemTrayIconComponent {
        DesktopApp& app;
        explicit Tray(DesktopApp& a):app(a){
            Image icon(Image::ARGB,36,36,true);
            Graphics g(icon);g.setColour(Colours::black);
            for(int i=0;i<5;++i){
                float h=30-std::abs(i-2)*10;
                g.fillRoundedRectangle(4+i*6,(36-h)*.5f,4,h,2);
            }
            setIconImage(icon,icon);
            setIconTooltip("PlayNTake");
        }
        void mouseDown(const MouseEvent& e)override{
            if(!e.mods.isPopupMenu()){app.toggleWindow();return;}
            PopupMenu menu;
            menu.addItem(1,app.window->isVisible()?"Hide PlayNTake":"Show PlayNTake");
            menu.addItem(2,"Quit PlayNTake");
            menu.showMenuAsync(PopupMenu::Options(),[safe=Component::SafePointer<Tray>(this)](int id){
                if(!safe)return;
                if(id==1)safe->app.toggleWindow();
                if(id==2)JUCEApplication::quit();
            });
        }
    };
    std::unique_ptr<Plugin> host;
    std::unique_ptr<PlayerWindow> window;
    std::unique_ptr<Tray> tray;
    AudioDeviceManager devices;
    EventHotKeyRef hotKey=nullptr;
    EventHandlerRef handler=nullptr;
    const String getApplicationName()override{return "PlayNTake";}
    const String getApplicationVersion()override{return JucePlugin_VersionString;}
    bool moreThanOneInstanceAllowed()override{return false;}
    void anotherInstanceStarted(const String&)override{if(window)window->show();}
    void toggleWindow(){
        if(window->isVisible())window->setVisible(false);
        else window->show();
    }
    static OSStatus shortcut(EventHandlerCallRef,EventRef event,void* context){
        EventHotKeyID id{};
        if(GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,nullptr,sizeof(id),nullptr,&id)
            || id.signature!=JucePlugin_PluginCode || id.id!=1)return eventNotHandledErr;
        static_cast<DesktopApp*>(context)->toggleWindow();
        return noErr;
    }
    void initialise(const String& args)override{
        host=std::make_unique<Plugin>();
        host->mac=true;
        auto err=devices.initialiseWithDefaultDevices(0,2);
        if(err.isNotEmpty())host->error="Preview output unavailable: "+err;
        devices.addAudioCallback(this);
        window=std::make_unique<PlayerWindow>(*host);
        tray=std::make_unique<Tray>(*this);
        EventTypeSpec type{kEventClassKeyboard,kEventHotKeyPressed};
        if(InstallApplicationEventHandler(shortcut,1,&type,this,&handler)!=noErr ||
           RegisterEventHotKey(kVK_ANSI_S,optionKey,{JucePlugin_PluginCode,1},GetApplicationEventTarget(),0,&hotKey)!=noErr)
            host->error="Option-S unavailable. Click the menu bar icon instead.";
        window->show();
        if(args=="--record-test")testRecording();
        if(args=="--smoke-test"){
            if(!hotKey || !err.isEmpty() || host->rec.armed || !window->isVisible())setApplicationReturnValue(1);
            toggleWindow();
            if(window->isVisible())setApplicationReturnValue(2);
            toggleWindow();
            Timer::callAfterDelay(350,[]{JUCEApplication::quit();});
        }
    }
    // Exercise Record/Stop in this application, using only our test player as input.
    NSTask* player=nil;
    File tone;
    void finishTest(int result){
        if(player.running)[player terminate];
        if(tone!=File())tone.deleteFile();
        setApplicationReturnValue(result);
        JUCEApplication::quit();
    }
    void testRecording(){
        tone=File::createTempFile(".wav");
        auto out=host->rec.createWav(tone,48000);
        edits::Buffer data(2,48000*8);
        for(int i=0;i<data.getNumSamples();++i)
            for(int c=0;c<2;++c)data.setSample(c,i,.016f*std::sin(MathConstants<double>::twoPi*440*i/48000));
        if(!out || !out->writeFromAudioSampleBuffer(data,0,data.getNumSamples()))return finishTest(10);
        out.reset();
        player=[NSTask new];
        player.executableURL=[NSURL fileURLWithPath:@"/usr/bin/afplay"];
        player.arguments=@[[NSString stringWithUTF8String:tone.getFullPathName().toRawUTF8()]];
        if(![player launchAndReturnError:nil])return finishTest(11);
        Timer::callAfterDelay(700,[this]{
            for(auto& src:audioSources(getpid()))for(auto object:src.objects){
                pid_t pid=0;UInt32 size=sizeof(pid);
                AudioObjectPropertyAddress addr{kAudioProcessPropertyPID,kAudioObjectPropertyScopeGlobal,0};
                if(!AudioObjectGetPropertyData(object,&addr,0,nullptr,&size,&pid) && pid==player.processIdentifier)
                    host->rec.target=String::fromUTF8(src.id.c_str());
            }
            if(host->rec.target.isEmpty())return finishTest(12);
            auto* panel=static_cast<Panel*>(window->getContentComponent());
            panel->record.onClick();
            Timer::callAfterDelay(2600,[this,panel]{
                if(!host->rec.writer)return finishTest(13);
                panel->record.onClick();
                auto take=host->rec.file;
                auto reader=edits::openAudio(take);
                if(!reader)return finishTest(14);
                auto n=int(std::min<int64_t>(reader->lengthInSamples,reader->sampleRate*4));
                edits::Buffer audio(2,n);
                if(n<4096 || !reader->read(&audio,0,n,0,true,true))return finishTest(15);
                std::complex<double> sum{};
                for(int i=0;i<n;++i)sum+=double(audio.getSample(0,i))*std::polar(1.,i*2*MathConstants<double>::pi*440/reader->sampleRate);
                double level=2*std::abs(sum)/n;
                printf("Standalone WAV: %d frames, %.0f Hz, 440 Hz amplitude %.6f\n",n,reader->sampleRate,level);
                reader.reset();take.deleteFile();
                finishTest(level>.0001 && host->rec.recordedSignal?0:16);
            });
        });
    }
    void shutdown()override{
        if(hotKey)UnregisterEventHotKey(hotKey);
        if(handler)RemoveEventHandler(handler);
        devices.removeAudioCallback(this);
        devices.closeAudioDevice();
        tray.reset();window.reset();host.reset();
    }
    void audioDeviceAboutToStart(AudioIODevice* device)override{
        host->prepareToPlay(device->getCurrentSampleRate(),device->getCurrentBufferSizeSamples());
    }
    void audioDeviceStopped()override{}
    void audioDeviceIOCallbackWithContext(const float* const*,int,float* const* outputs,int channels,
                                          int count,const AudioIODeviceCallbackContext&)override{
        if(!channels)return;
        juce::AudioBuffer<float> block(outputs,channels,count);
        block.clear();host->preview.mix(block,host->hostRate);
    }
};
START_JUCE_APPLICATION(DesktopApp)
