#include "Main.mm"
#import <ImageIO/ImageIO.h>
int main(){
    ScopedJuceInitialiser_GUI gui;
    Plugin p;
    p.seconds=10;
    p.prepareToPlay(48000,512);
    { Plugin fresh; fresh.prepareToPlay(48000,512); Panel idle(fresh);
      auto blank=idle.createComponentSnapshot(idle.getLocalBounds());
      FileOutputStream out(File::getCurrentWorkingDirectory().getChildFile("build/idle.png"));
      out.setPosition(0);out.truncate();PNGImageFormat().writeImageToStream(blank,out); }
    Panel panel(p);
    juce::AudioBuffer<float> audio(2,512);
    for(int j=0;j<938;j++){
        for(int i=0;i<512;i++){
            double t=(512*j+i)/48000.;
            int chords[][3]={{48,52,55},{53,57,60},{55,59,62},{57,60,64},{48,52,55}};
            float v=0;
            for(int m:chords[std::min(4,int(t/2))])
                v+=.31*sin(6.2831853*t*440*std::exp2((m-69)/12.))*(.21+.75*exp(-5*fmod(t,.5)));
            for(int c=0;c<2;c++) audio.setSample(c,i,v);
        }
        p.rec.track(audio);
    }
    panel.timerCallback();
    if(panel.sampleAt(246)!=0 || panel.sampleAt(786)!=480000 || panel.sampleAt(516)!=240000) return 1;
    panel.scan.wait();panel.timerCallback();
    for(int i=0;i<30;++i) panel.animate(.55f,1.f/30);
    #ifdef EDITOR_SHOT
    panel.zoom(516,1,0);panel.selected=true;panel.lo=172800;panel.hi=297600;
    ++panel.revision;panel.timerCallback();panel.scan.wait();panel.timerCallback();
    panel.skin.phase=.43f;
    #endif
    auto image=panel.createComponentSnapshot(panel.getLocalBounds());
    #ifdef EDITOR_SHOT
    FileOutputStream editor(File::getCurrentWorkingDirectory().getChildFile("Editor.png"));
    editor.setPosition(0);editor.truncate();
    return PNGImageFormat().writeImageToStream(image,editor)?0:2;
    #elif !defined(DESIGN_PREVIEW)
    FileOutputStream classic(File::getCurrentWorkingDirectory().getChildFile("build/installed.png"));
    classic.setPosition(0); classic.truncate();
    return PNGImageFormat().writeImageToStream(image,classic)?0:2;
    #else
    NSURL* url=[NSURL fileURLWithPath:[[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:@"build/PlayNTake-Pulse-v3.gif"]];
    auto dest=CGImageDestinationCreateWithURL((__bridge CFURLRef)url,CFSTR("com.compuserve.gif"),96,nullptr);
    if(!dest)return 3;
    CGImageDestinationSetProperties(dest,(__bridge CFDictionaryRef)@{@"{GIF}":@{@"LoopCount":@0}});
    Image strip(Image::RGB,660,502,true);
    for(int frame=0;frame<96;++frame){
        @autoreleasepool {
            panel.animate(.055f+.8f*std::exp(-.31f*(frame%10)),.05f);
            panel.skin.phase=(frame%48)/48.f;
            panel.skin.beat=(frame%12)/12.f;
            panel.skin.kick=std::exp(-4.3f*panel.skin.beat);
            panel.level=.23f+.74f*std::exp(-2.6f*panel.skin.beat);
            panel.skin.energy=.84f+.16f*panel.skin.kick;
            panel.hover=frame*540/96;
            float scale=1.f+.113f*panel.skin.kick;
            panel.record.setTransform(AffineTransform::scale(scale,scale,110,171));
            auto snap=panel.createComponentSnapshot(panel.getLocalBounds());
            {
                Graphics g(snap);
                int x=246+panel.hover;
                g.reduceClipRegion(panel.wave);
                g.setGradientFill(ColourGradient(Colour(0x00ffffff),x-52,0,Colour(0x94f8edff),x,0,false));
                g.fillRect(x-52,101,52,132);
                g.setColour(Colours::white);g.fillRect(x,101,2,132);
            }
            if(frame==0 || frame==4 || frame==11){
                Graphics g(strip);
                g.drawImage(snap,frame==0?0:frame==4?220:440,0,220,502,0,0,220,502);
            }
            if(frame==4)image=snap;
            MemoryOutputStream encoded;
            PNGImageFormat().writeImageToStream(snap,encoded);
            NSData* bytes=[NSData dataWithBytes:encoded.getData() length:encoded.getDataSize()];
            auto src=CGImageSourceCreateWithData((__bridge CFDataRef)bytes,nullptr);
            CGImageDestinationAddImageFromSource(dest,src,0,(__bridge CFDictionaryRef)@{@"{GIF}":@{@"DelayTime":@0.04}});
            CFRelease(src);
        }
    }
    FileOutputStream sheet(File::getCurrentWorkingDirectory().getChildFile("build/Pulse-v3-frames.png"));
    sheet.setPosition(0);sheet.truncate();PNGImageFormat().writeImageToStream(strip,sheet);
    bool ok=CGImageDestinationFinalize(dest);
    CFRelease(dest);
    if(!ok)return 4;
    FileOutputStream out(File::getCurrentWorkingDirectory().getChildFile("build/Pulse-v3.png"));
    out.setPosition(0);out.truncate();
    return PNGImageFormat().writeImageToStream(image,out)?0:2;
    #endif
}
