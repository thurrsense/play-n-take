#include <iostream>
#include "Main.mm"
int main(){
    ScopedJuceInitialiser_GUI gui;
    Plugin p;
    p.prepareToPlay(48000,512);
    Panel panel(p);
    const auto transport=panel.listen.getBounds();
    if(!panel.listen.isVisible() || panel.listen.isEnabled() ||
       transport.getY()!=panel.loop.getY() || transport.getRight()>=panel.loop.getX())return 68;
    if(p.seconds!=0 || p.rec.armed || p.rec.pipe || panel.length.getText()!="0 s") return 9;
    if(!panel.power.isEnabled())return 72;
    panel.power.onClick();
    if(!p.rec.armed || p.seconds!=10 || panel.length.getText()!="10 s" || panel.power.getButtonText()!="Disable")return 73;
    panel.power.onClick();
    if(p.rec.armed || p.seconds!=0 || !panel.record.isEnabled() || panel.length.getText()!="0 s")return 74;
    panel.length.setSelectedId(16,sendNotificationSync);
    panel.power.onClick();
    panel.power.onClick();
    if(!p.rec.armed || p.seconds!=15 || panel.length.getText()!="15 s")return 75;
    panel.power.onClick();
    if(p.rec.armed || p.seconds!=0)return 76;
    puts("Capture from manual mode, switch off and restore history OK");
    p.mac=true; panel.reset(false);
    if(p.rec.pipe || p.rec.armed) return 10;
    panel.track.onClick();
    for(int value:{5,10,15,30,0}){
        panel.length.setSelectedId(value+1,sendNotificationSync);
        if(p.rec.armed!=(value!=0)) return 11;
        MemoryBlock state; p.getStateInformation(state);
        Plugin restored; restored.seconds=15; restored.setStateInformation(state.getData(),state.getSize());
        if(restored.seconds!=value) return 12;
    }
    p.setPlayConfigDetails(2,2,48000,512);
    panel.record.onClick(); if(!p.rec.writer || panel.power.isEnabled()) return 1;
    juce::AudioBuffer<float> b(2,512);
    MidiBuffer midi;
    for(int i=0;i<512;i++){ b.setSample(0,i,0.25f); b.setSample(1,i,-0.5f); }
    for(int i=0;i<100;i++) p.processBlock(b,midi);
    panel.record.onClick(); if(p.rec.armed || p.rec.pipe || !panel.manual) return 13;
    WavAudioFormat wav;
    std::unique_ptr<AudioFormatReader> reader(wav.createReaderFor(p.rec.file.createInputStream().release(),true));
    if(!reader || reader->lengthInSamples!=51200 || reader->bitsPerSample!=24 || reader->sampleRate!=48000 || reader->numChannels!=2) return 2;
    b.clear();
    if(!reader->read(&b,0,512,50688,true,true) || fabs(b.getSample(0,511)-.25)>.00001 || fabs(b.getSample(1,511)+.5)>.00001) return 3;
    panel.scan.wait();panel.timerCallback();
    if(panel.music.frames.empty())return 18;
    if(panel.total()!=51200 || panel.sampleAt(516)!=25600)return 26;
    auto gesture=[&](float x,float y){
        return MouseEvent(Desktop::getInstance().getMainMouseSource(),{x,y},{},0,0,0,0,0,
                          &panel,&panel,Time::getCurrentTime(),{x,y},{},0,false);
    };
    panel.mouseMagnify(gesture(381,80),2.f);
    if(panel.span!=51200)return 69;
    panel.mouseMagnify(gesture(381,165),2.f);
    if(panel.span!=25600 || panel.sampleAt(381)!=12800)return 70;
    MouseWheelDetails swipe{};swipe.deltaX=-.1f;swipe.deltaY=.002f;
    panel.mouseWheelMove(gesture(381,165),swipe);
    if(panel.span!=25600 || panel.left<=6400)return 71;
    panel.mouseMagnify(gesture(381,165),.5f);
    if(panel.span!=51200 || panel.left!=0)return 72;
    puts("Trackpad pinch, focus, bounds and horizontal pan OK");
    panel.mouseMagnify(gesture(516,165),2.f);
    if(panel.span!=25600 || panel.sampleAt(516)!=25600 || panel.sampleAt(246)!=12800)return 27;
    if(!panel.listen.isVisible())return 39;
    panel.selecting=true;panel.updateListenButton();
    if(!panel.listen.isVisible() || panel.listen.isEnabled())return 40;
    panel.selecting=false;
    panel.selected=true;panel.lo=12800;panel.hi=36800;++panel.revision;
    panel.timerCallback();
    panel.scan.wait();panel.timerCallback();
    if(std::abs(panel.music.duration-.5)>.00001)return 28;
    auto press=[&](int code,int mods=0){return panel.keyPressed(KeyPress(code,ModifierKeys(mods),0));};
    auto cmd=ModifierKeys::commandModifier;
    if(press('F',cmd) || !press('F') || panel.left!=12800 || panel.span!=24000)return 80;
    if(!press(KeyPress::escapeKey) || panel.selected || panel.span!=24000 || panel.hi!=51200)return 81;
    if(!press('A',cmd) || !panel.selected || panel.lo || panel.hi!=51200)return 82;
    if(!press('Z',cmd) || panel.selected || !press('Z',cmd) || panel.hi!=36800)return 83;
    if(!press('Z',cmd) || panel.span!=25600 || !panel.selected || press('Z',cmd))return 84;
    if(panel.finderTarget()!=p.rec.file)return 85;
    panel.saveFavorite();
    panel.favoriteJob.wait();panel.pollFavorite();
    auto fav=panel.lastSaved;
    if(fav.getParentDirectory()!=Recorder::folder().getChildFile("Favorites") || !fav.existsAsFile())return 86;
    auto favReader=edits::openAudio(fav);
    if(!favReader || favReader->lengthInSamples!=24000)return 87;
    favReader.reset();fav.deleteFile();
    puts("Selection shortcuts, undo, Finder target and favorite WAV OK");
    edits::Clip part{panel.view,0,0,{}};
    if(!part.open(p.rec.file))return 29;
    part.first=panel.lo;part.last=panel.hi;
    auto slice=part.render(p.rec,false,false);
    auto sliceStream=slice.createInputStream();if(!sliceStream)return 30;
    std::unique_ptr<AudioFormatReader> sliced(wav.createReaderFor(sliceStream.release(),true));
    if(!sliced || sliced->lengthInSamples!=24000)return 31;
    juce::AudioBuffer<float> expected(2,24000);
    if(!sliced->read(&expected,0,24000,0,true,true))return 32;
    if(expected.getSample(0,0)!=0 || expected.getSample(1,23999)!=0 ||
       std::abs(expected.getSample(0,72)-.125f)>.00001 || std::abs(expected.getSample(0,144)-.25f)>.00001)return 33;
    if(!panel.listen.isVisible() || !panel.listen.isEnabled() || panel.listen.getBounds()!=transport)return 41;
    panel.toggleListen();
    if(!panel.listen.isVisible() || panel.listen.getBounds()!=transport || panel.listen.getButtonText()!="Stop")return 42;
    for(int i=0;i<500 && !p.preview.finished;i++)Thread::sleep(2);
    if(!p.preview.finished || p.preview.failed)return 34;
    juce::AudioBuffer<float> heard(2,24001);heard.clear();p.processBlock(heard,midi);
    if(p.preview.active)return 35;
    panel.timerCallback();
    if(!panel.listen.isVisible() || !panel.listen.isEnabled() || panel.listen.getBounds()!=transport)return 43;
    for(int c=0;c<2;++c)for(int j=0;j<24000;++j)
        if(std::abs(heard.getSample(c,j)-expected.getSample(c,j))>.00001)return 36;
    p.preview.play(expected,{},0,24000,48000,false,true);
    for(int i=0;i<500 && !p.preview.finished;i++)Thread::sleep(2);
    heard.clear();p.preview.mix(heard,44100);
    if(p.preview.active || std::abs(heard.getSample(1,21000)+.5f)>.00001 || heard.getSample(1,22051)!=0)return 37;
    panel.fullView();
    if(!panel.listen.isVisible() || panel.listen.getButtonText()!="Play")return 44;
    if(panel.selected || panel.lo || panel.hi!=51200 || panel.span!=51200)return 38;
    sliced.reset();slice.deleteFile();
    puts("Selection, zoom, analysis, 3 ms fades, playback and rate conversion OK");
    reader.reset();p.rec.file.deleteFile();
    puts("Track WAV OK");
    for(int seconds:{5,10,15,30}){
        if(!p.rec.arm(false,48000,seconds)) return 4;
        int n=seconds*48000;
        for(int i=0;i<n+96000;i+=512){
            for(int j=0;j<512;j++){
                float value=((i+j)%1024)/2048.f;
                b.setSample(0,j,value); b.setSample(1,j,-value);
            }
            p.processBlock(b,midi);
        }
        juce::AudioBuffer<float> snapshot;
        if(!p.rec.history.copy(snapshot)||snapshot.getNumSamples()!=n) return 5;
        auto first=p.rec.history.end.load()-n;
        for(int j=0;j<n;j++)
            if(snapshot.getSample(0,j)!=((first+j)%1024)/2048.f) return 6;
        b.clear();p.processBlock(b,midi);
        auto file=p.rec.exportClip(snapshot,125,637);
        reader.reset(wav.createReaderFor(file.createInputStream().release(),true));
        if(!reader || reader->lengthInSamples!=512 || !reader->read(&b,0,512,0,true,true)) return 7;
        for(int j=0;j<512;j++)
            if(fabs(b.getSample(1,j)+snapshot.getSample(0,j+125))>.00001) return 8;
        reader.reset();file.deleteFile();
        printf("%d s history and selection WAV OK\n",seconds);
    }
    harmony::Analyzer detector;
    if(!detector.run({},48000,p.rec.file).frames.empty()) return 14;
    for(int rate:{44100,48000,96000}){
        juce::AudioBuffer<float> signal(2,rate*6);
        signal.clear();
        auto add=[&](int sec,std::initializer_list<int> notes){
            for(int m:notes) for(int i=0;i<rate;i++){
                double phase=MathConstants<double>::twoPi*i*440*std::exp2((m-69)/12.)/rate;
                float x=.12*(sin(phase)+.25*sin(2*phase)+.14*sin(3*phase));
                signal.addSample(0,sec*rate+i,x);
                signal.addSample(1,sec*rate+i,-x);
            }
        };
        add(0,{48,52,55}); add(1,{53,57,60}); add(2,{55,59,62,65});
        add(3,{48,52,55});add(4,{57,60,64});add(5,{48,52,55});
        auto result=detector.run(signal,rate);
        std::cout<<rate<<" Hz key "<<result.key<<" | ";
        for(int i:{2,7,12,17,22,27}) std::cout<<result.frames[i].chord<<" ";
        std::cout<<std::endl;
        if(!result.key.startsWith("C major") || result.frames[2].chord!="C" ||
           result.frames[12].chord!="G7" || result.frames[22].chord!="Am") return 15;
        signal.clear();add(0,{30});add(1,{69});
        auto bass=detector.analyze(signal,0,int(rate*.32),rate);
        auto lead=detector.analyze(signal,rate,int(rate*.32),rate);
        std::cout<<bass.notes<<" "<<lead.notes<<std::endl;
        if(bass.notes!="F#1" || lead.notes!="A4")return 16;
        Random noise(234);
        for(int i=0;i<rate;i++) signal.setSample(0,2*rate+i,noise.nextFloat()-.5f);
        if(detector.analyze(signal,rate*2,int(rate*.32),rate).notes.isNotEmpty())return 17;
    }
    for(int bpm:{75,90,120,128,140,174}){
        juce::AudioBuffer<float> clicks(2,48000*10);
        clicks.clear();
        for(int i=0;i<clicks.getNumSamples();i++){
            double t=std::fmod(i/48000.,60./bpm);
            clicks.setSample(0,i,std::sin(800*t)*std::exp(-45*t));
        }
        int detected=edits::tempo(clicks,nullptr,48000);
        std::cout<<bpm<<" -> "<<detected<<std::endl;
        if(std::abs(detected-bpm)>1)return 19;
    }
    juce::AudioBuffer<float> raw(2,96000);raw.clear();
    raw.setSample(0,20000,.25f);raw.setSample(1,70000,-.75f);
    edits::Clip clip{raw,0,96000,{}};
    auto changed=clip.render(p.rec,true,true);
    auto input=changed.createInputStream();if(!input)return 20;
    reader.reset(wav.createReaderFor(input.release(),true));
    if(!reader||reader->lengthInSamples!=50481)return 21;
    reader->read(&b,0,512,0,true,true);
    if(std::abs(b.getSample(1,240)+.75)>.00001)return 22;
    reader.reset();changed.deleteFile();
    harmony::Result song;
    song.duration=2;song.bpm=120;song.frames.resize(4);
    song.frames[0].midi={60,64,67};song.frames[1].midi={60,64,67};
    song.frames[3].midi={69};
    auto path=writeNotes(song);MidiFile smf;
    auto stream=path.createInputStream();
    if(!stream || !smf.readFrom(*stream))return 23;
    smf.convertTimestampTicksToSeconds();
    int notes=0;
    for(auto* ev:*smf.getTrack(0))if(ev->message.isNoteOn()){
        ++notes;
        if(!ev->noteOffObject || (ev->message.getNoteNumber()==60 &&
           std::abs(ev->noteOffObject->message.getTimeStamp()-1)>.0001))return 24;
    }
    stream.reset();path.deleteFile();
    if(notes!=4)return 25;
    puts("Trim, reverse, MIDI OK");
    {
        Plugin host;host.prepareToPlay(48000,512);
        Panel ui(host);
        auto file=Recorder::newFile();
        edits::Buffer beat(2,88200);beat.clear();
        for(int i=0;i<4;i++)for(int j=0;j<3200;j++)
            beat.setSample(0,4410+i*22050+j,float(.55*std::cos(j*.06)));
        auto writer=host.rec.createWav(file,44100);
        if(!writer || !writer->writeFromAudioSampleBuffer(beat,0,88200))return 45;
        writer.reset();
        auto original=file.getSize();
        ui.filesDropped({file.getFullPathName()},0,0);
        if(ui.currentRate()!=44100 || ui.total()!=88200 || !ui.manual || host.rec.armed)return 46;
        if(ui.waveTask.valid())ui.waveTask.wait();
        ui.timerCallback();
        ui.slices.setToggleState(true,dontSendNotification);ui.slices.onClick();
        std::cout<<"Attacks: "<<ui.marks.size()<<std::endl;
        if(ui.marks.size()!=4)return 47;
        ui.pickSlice(60);
        if(!ui.selected || std::abs(ui.hi-ui.lo-22050)>170)return 48;
        ui.loop.setToggleState(true,dontSendNotification);ui.loop.onClick();
        edits::Buffer listen(2,1024);
        for(int i=0;i<95;i++){
            for(int t=0;t<500 && host.preview.written-host.preview.readPos<2048;t++)Thread::sleep(1);
            listen.clear();host.preview.mix(listen,48000);
            if(!host.preview.active || host.preview.cursor<ui.lo || host.preview.cursor>=ui.hi)return 49;
        }
        ui.loop.setToggleState(false,dontSendNotification);ui.loop.onClick();
        if(host.preview.active)return 50;
        edits::Clip source{ui.view,0,0,{}};
        if(!source.open(ui.currentFile()))return 51;
        source.first=ui.lo;source.last=ui.hi;
        auto output=source.render(host.rec,false,false);
        auto exported=edits::openAudio(output);
        if(!exported || exported->sampleRate!=44100 || exported->lengthInSamples!=ui.hi-ui.lo || file.getSize()!=original)return 52;
        // A self-drop must not replace the source. The same file can still
        // be imported independently after the native drag ends.
        int a=ui.lo,b=ui.hi;
        ui.outgoingWav=output;
        StringArray dropped{output.getFullPathName()};
        if(ui.isInterestedInFileDrag(dropped))return 56;
        ui.filesDropped(dropped,100,100);
        if(ui.currentFile()!=file || ui.lo!=a || ui.hi!=b || ui.total()!=88200)return 57;
        ui.outgoingWav=File();
        if(!ui.isInterestedInFileDrag(dropped))return 58;
        std::array<float,540> originalPeaks;
        std::copy_n(ui.peaks,540,originalPeaks.begin());
        auto flip=[&](bool on){ui.reverse.setToggleState(on,dontSendNotification);ui.reverse.onClick();};
        flip(true);
        if(ui.lo!=88200-b || ui.hi!=88200-a || ui.sourceRange(ui.lo,ui.hi)!=Range<int>(a,b))return 59;
        if(!std::equal(originalPeaks.rbegin(),originalPeaks.rend(),ui.peaks))return 60;
        ui.toggleListen();
        for(int i=0;i<500 && !host.preview.finished;i++)Thread::sleep(2);
        if(!host.preview.finished || host.preview.failed)return 61;
        int previous=ui.lo;
        for(int k=0;k<20;k++){
            listen.clear();host.preview.mix(listen,44100);
            if(host.preview.cursor<=previous || host.preview.cursor>=ui.hi)return 62;
            previous=host.preview.cursor;
            if(k==0 && listen.getMagnitude(0,1024)>.001f)return 63;
            if(k==19 && listen.getMagnitude(0,1024)<.4f)return 64;
        }
        host.preview.stop();
        flip(false);
        if(ui.lo!=a || ui.hi!=b || !std::equal(originalPeaks.begin(),originalPeaks.end(),ui.peaks))return 65;
        ui.zoom(350,1,0);
        int start=ui.left;
        flip(true);
        if(ui.left!=ui.total()-start-ui.span)return 66;
        while(ui.waveTask.valid()){ui.waveTask.wait();ui.updatePeaks();}
        auto region=ui.sourceRange(ui.left,ui.left+ui.span);
        if(region.getStart()!=start)return 67;
        flip(false);
        ui.fullView();
        puts("Mirrored waveform, zoom, selection, forward cursor, reversed audio and self-drop OK");
        exported.reset();output.deleteFile();
        auto aiff=Recorder::newFile().withFileExtension("aiff");
        auto stream=aiff.createOutputStream();
        std::unique_ptr<AudioFormatWriter> ai(AiffAudioFormat().createWriterFor(stream.release(),48000,2,16,{},0));
        if(!ai || !ai->writeFromAudioSampleBuffer(beat,0,88200))return 53;
        ai.reset();
        for(auto path:{aiff,File::getCurrentWorkingDirectory().getChildFile("JUCE/examples/Assets/Notifications/sounds/isntit.mp3")}){
            ui.filesDropped({path.getFullPathName()},0,0);
            if(ui.currentFile()!=path || ui.total()<=0)return 54;
            if(ui.waveTask.valid())ui.waveTask.wait();
            ui.timerCallback();
            if(ui.scan.valid())ui.scan.wait();
            ui.timerCallback();
            if(ui.scan.valid())ui.scan.wait();
            ui.timerCallback();
            if(ui.music.frames.empty() || !host.error.isEmpty())return 55;
        }
        file.deleteFile();aiff.deleteFile();
        puts("WAV, AIFF, MP3, Smart Slice, loop wrap and single-pass export OK");
    }
}
