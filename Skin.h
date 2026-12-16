#pragma once
struct Skin : LookAndFeel_V4 {
    const Colour ink{0xff15131e},cyan{0xff80e5e2},pink{0xfff39dbf},ice{0xfff6f1fa};
    static Font face(float size){
        return Font(FontOptions("Avenir Next", "Demi Bold",size)).withExtraKerningFactor(size<14?.1f:.012f);
    }
    Font getComboBoxFont(ComboBox&) override{return face(16);}
    static void label(Graphics& g,String text,Colour c,int x,int y,int w,int h,float size,int align=Justification::centred){
        g.setColour(c);
        g.setFont(face(size));
        g.drawText(text,x,y,w,h,align);
    }
    static void metal(Graphics& g,float y,float h,Colour top,Colour bottom){
        g.setGradientFill(ColourGradient(top,0,y,bottom,0,y+h,false));
    }
    void drawButtonBackground(Graphics& g,Button& b,const Colour& colour,bool over,bool down)override{
        auto rect=b.getLocalBounds().toFloat().reduced(.6f);
        bool core=b.getName()=="core";
        auto c=b.getToggleState() || colour==cyan?cyan:Colour(0xff34313f);
        if(core) c=b.getButtonText()=="Stop"?Colour(0xffae3356):Colour(0xff383441);
        if(over)c=c.brighter(.11f);
        if(down)c=c.darker(.17f);
        if(!b.isEnabled())c=c.darker(.18f);
        if(core){
            metal(g,1,86,c.brighter(.11f),c.darker(.28f));
            g.fillEllipse(rect);
            g.setColour(ice.withAlpha(.22f));g.drawEllipse(rect,1);
        }else{
            g.setColour(c);g.fillRoundedRectangle(rect,7);
            g.setColour(ice.withAlpha(.09f));g.drawRoundedRectangle(rect,7,1);
        }
    }
    void drawButtonText(Graphics& g,TextButton& b,bool,bool)override{
        bool core=b.getName()=="core";
        auto c=b.getToggleState() || b.findColour(TextButton::buttonColourId).getPerceivedBrightness()>.65f?ink:ice;
        if(b.getName()=="transport"){
            const bool playing=b.getButtonText()=="Stop";
            g.setColour((playing?pink:cyan).withAlpha(b.isEnabled()?1.f:.32f));
            const float x=b.getWidth()*.5f,y=b.getHeight()*.5f;
            if(playing)g.fillRoundedRectangle(x-5.5f,y-5.5f,11,11,1.8f);
            else{
                Path triangle;
                triangle.addTriangle(x-4,y-6,x+6,y,x-4,y+6);
                g.fillPath(triangle);
            }
            return;
        }
        if(b.getName()=="macInput" || b.getName()=="trackInput"){
            g.setColour(c.withAlpha(b.isEnabled()?1.f:.55f));
            float x=b.getWidth()*.5f,y=b.getHeight()*.5f;
            if(b.getName()=="macInput"){
                g.drawRoundedRectangle(x-12,y-9,24,15,2.5f,1.6f);
                g.drawLine(x,y+6,x,y+9,1.6f);
                g.drawLine(x-6,y+9,x+6,y+9,1.6f);
                for(int i=-2;i<=2;++i){
                    float h=4-1.4f*std::abs(i);
                    g.fillRoundedRectangle(x+i*3-.8f,y-1.5f-h,1.6f,2*h,.7f);
                }
            }else{
                for(int i=-2;i<=2;++i){
                    float h=std::array<float,5>{3,7,10,5,3}[i+2];
                    g.fillRoundedRectangle(x+i*4-1.15f,y-h,2.3f,2*h,1);
                }
            }
            return;
        }
        if(b.getName()=="power" && b.getButtonText()!="Manual"){
            bool on=b.getButtonText()=="Disable";
            g.setColour((on?cyan:ice).withAlpha(b.isEnabled()?1.f:.6f));
            float x=b.getWidth()*.5f,y=b.getHeight()*.5f;
            Path arc;
            arc.addCentredArc(x,y+1,8,8,0,.60f,MathConstants<float>::twoPi-.60f,true);
            arc.startNewSubPath(x,y-9);arc.lineTo(x,y);
            g.strokePath(arc,PathStrokeType(2,PathStrokeType::curved,PathStrokeType::rounded));
            return;
        }
        if(core){
            g.setColour(b.getButtonText()=="Stop"?ice:pink);
            if(b.getButtonText()=="Stop") g.fillRoundedRectangle(37,23,14,14,2);
            else g.fillEllipse(37,23,14,14);
        }
        label(g,core?b.getButtonText().toUpperCase():b.getButtonText(),c.withAlpha(b.isEnabled()?1.f:.65f),0,core?13:0,b.getWidth(),b.getHeight(),core?12:16);
    }
    void speaker(Graphics& g,float level){
        const float x=110,y=171;
        auto disc=[&](float radius,unsigned top,unsigned bottom){
            metal(g,y-radius,2*radius,Colour(top),Colour(bottom));
            g.fillEllipse(x-radius,y-radius,2*radius,2*radius);
        };
        disc(94,0xffbb668c,0xffffcede);
        disc(92,0xff372736,0xff231c29);
        disc(89,0xff514655,0xff17141f);
        disc(86,0xff181621,0xff282533);
        for(int i=0;i<81;++i){
            float a=(i-40)*MathConstants<float>::pi/50;
            float dx=std::sin(a),dy=-std::cos(a);
            float inside=i%5?75:71;
            g.setColour(i<level*81?(i>70?pink:cyan):Colour(0xff625d70));
            g.drawLine(x+inside*dx,y+inside*dy,x+81*dx,y+81*dy,i%5?1.2f:1.9f);
        }
        // A damped cone surrounded by two travelling light fronts.
        float cone=56+9*kick;
        auto light=Colour(0xffad94ff).interpolatedWith(Colour(0xff77faff),.5f+.5f*std::cos(phase*MathConstants<float>::twoPi));
        disc(68,0xff0f0b20,0xff302342);
        for(int i=0;i<6;i++){
            float radius=46+(cone-46)*i/5;
            g.setColour(light.withAlpha(.13f+.07f*i));
            g.drawEllipse(x-radius,y-radius,2*radius,2*radius,1);
        }
        auto ring=[&](float radius,float intensity){
            for(int i=5;i>0;--i){
                g.setColour(light.withAlpha(intensity*(i==1?.95f:.08f)));
                g.drawEllipse(x-radius,y-radius,2*radius,2*radius,2.4f*i);
            }
            g.setColour(ice.withAlpha(intensity*.9f));
            g.drawEllipse(x-radius,y-radius,2*radius,2*radius,1.1f);
        };
        ring(cone,.48f+.48f*kick);
        for(float t:{beat,beat-.19f}){
            if(t<0)continue;
            ring(47+46*(1-std::pow(1-t,2.f)),std::pow(1-t,1.35f));
        }
        for(int i=0;i<12;++i){
            float angle=(phase+i/12.f)*MathConstants<float>::twoPi;
            float radius=50+32*beat;
            float u=x+radius*std::cos(angle),v=y+radius*std::sin(angle);
            g.setColour(ice.withAlpha(.8f*(1-beat)));
            g.fillEllipse(u-1.5f,v-1.5f,3,3);
        }
        label(g,"PEAK",Colour(0xffb5aabd),90,237,40,16,11);
    }
    void logo(Graphics& g){
        Graphics::ScopedSaveState save(g);
        g.addTransform(AffineTransform::shear(-.15f,0));
        auto font=Font(FontOptions("Avenir Next","Heavy",27)).withExtraKerningFactor(-.035f);
        g.setFont(font);g.setColour(ink);
        g.drawFittedText("PLAYNTAKE",15,19,200,34,Justification::centred,1);
    }
    float energy=0,phase=0,beat=1,kick=0;
    void flames(Graphics& g){
        Graphics::ScopedSaveState save(g);
        Path casing;
        casing.addRectangle(-20,-20,860,550);
        g.reduceClipRegion(casing);
        Path field;
        field.startNewSubPath(0,350);
        field.cubicTo(32,364,55,292,105,317);
        field.cubicTo(155,350,181,292,213,330);
        field.lineTo(775,330);field.cubicTo(787,366,779,409,814,413);field.lineTo(814,502);field.lineTo(0,502);
        field.closeSubPath();
        auto enamel=[&](const Path& p,Colour top,Colour bottom,float y){
            g.setColour(Colour(0xff47304d));
            g.strokePath(p,PathStrokeType(2,PathStrokeType::curved));
            metal(g,y,500-y,top,bottom);g.fillPath(p);
            g.setColour(Colour(0x22ffffff));
            g.strokePath(p,PathStrokeType(1.3f));
        };
        enamel(field,Colour(0xffd77fa4),Colour(0xff544464),325);
        Path f;
        f.startNewSubPath(-6,494);
        f.cubicTo(49,473,-5,431,30,383);
        f.cubicTo(11,427,74,463,61,407);
        f.cubicTo(52,371,22,343,57,289);
        f.cubicTo(39,354,112,353,83,436);
        f.cubicTo(69,476,124,489,116,450);
        f.cubicTo(110,421,95,415,112,378);
        f.cubicTo(107,407,143,422,143,384);
        f.cubicTo(144,350,112,327,145,286);
        f.cubicTo(129,330,191,338,161,406);
        f.cubicTo(139,457,191,463,182,426);
        f.cubicTo(173,393,182,368,206,348);
        f.cubicTo(178,404,233,415,208,472);
        f.cubicTo(199,493,235,501,244,478);
        for(int i=0;i<5;++i){
            float x=244+114*i;
            float top=i%2?404:386;
            f.cubicTo(x+10,463,x-7,445,x+15,top);
            f.cubicTo(x+4,447,x+47,451,x+29,481);
            f.cubicTo(x+21,498,x+66,491,x+53,467);
            f.cubicTo(x+48,457,x+42,453,x+53,441);
            f.cubicTo(x+49,456,x+79,472,x+75,443);
            f.cubicTo(x+72,426,x+61,420,x+86,top);
            f.cubicTo(x+69,437,x+110,439,x+92,470);
            f.cubicTo(x+81,490,x+107,495,x+114,478);
        }
        f.lineTo(820,508);f.lineTo(-6,508);f.closeSubPath();
        enamel(f,Colour(0xff86bfda),Colour(0xffb8deeb),338);
        if(energy>.001f){
            // Iridescent enamel, clipped to the original flame silhouettes.
            Graphics::ScopedSaveState layer(g);
            g.reduceClipRegion(f);
            const Colour blue(0xff70deff),lilac(0xffd5acff),glint(0xffedffff);
            auto hue=[&](float t){
                float mix=.5f+.5f*std::sin(MathConstants<float>::twoPi*(t+phase));
                return blue.interpolatedWith(lilac,mix).withAlpha(energy);
            };
            ColourGradient wash(hue(0),0,290,hue(1),90,510,false);
            for(int i=1;i<20;++i) wash.addColour(i/20.,hue(i/20.f));
            g.setGradientFill(wash);g.fillRect(0,280,230,230);
            float y=592-406*phase;
            ColourGradient shine(glint.withAlpha(0.f),0,y-52,glint.withAlpha(0.f),38,y+52,false);
            shine.addColour(.30,glint.withAlpha(.12f*energy));
            shine.addColour(.50,glint.withAlpha(.68f*energy));
            shine.addColour(.57,glint.withAlpha(.38f*energy));
            shine.addColour(.85,glint.withAlpha(.07f*energy));
            g.setGradientFill(shine);g.fillRect(0,280,230,230);
            g.setColour(glint.withAlpha(.55f*energy));
            g.strokePath(f,PathStrokeType(2.f));
            // Four-point highlights appear in sequence on the rising light.
            for(auto pt:{juce::Point<float>(63,375),juce::Point<float>(151,362),juce::Point<float>(192,442),juce::Point<float>(28,468)}){
                float a=std::max(0.f,1.f-std::abs(pt.y-y+.365f*pt.x)/38)*energy;
                if(a<.05f) continue;
                float size=11*a;
                ColourGradient glow(glint.withAlpha(a*.75f),pt.x,pt.y,glint.withAlpha(0.f),pt.x+size,pt.y,true);
                g.setGradientFill(glow);g.fillEllipse(pt.x-size,pt.y-size,2*size,2*size);
                Path star;
                star.addStar(pt,4,size*.15f,size,0);
                g.setColour(Colours::white.withAlpha(a));g.fillPath(star);
            }
        }
        Path drop;
        drop.startNewSubPath(62,510);
        drop.cubicTo(67,486,33,484,49,450);
        drop.cubicTo(44,479,106,481,91,510);
        drop.closeSubPath();
        drop.startNewSubPath(150,510);
        drop.cubicTo(171,491,118,478,143,442);
        drop.cubicTo(129,466,207,484,179,510);
        drop.closeSubPath();
        enamel(drop,Colour(0xff765279),Colour(0xff594666),442);
    }
    void chassis(Graphics& g,float level){
        g.fillAll(Colour(0xff171620));
        metal(g,0,502,Colour(0xffffb6cf),Colour(0xffbe5b87));
        g.fillRect(0,0,220,502);
        {
            Graphics::ScopedSaveState save(g);
            g.reduceClipRegion(0,0,220,502);
            g.addTransform(AffineTransform::scale(1.05f,1.02f).translated(-4,0));
            flames(g);
        }
        logo(g);
        label(g,"S T E R E O   /   0 2",ink,10,49,200,16,11);
        speaker(g,level);
        g.setColour(ink);g.fillRoundedRectangle(38,269,144,31,6);
        for(int i=0;i<23;++i){
            float wave=.5f+.5f*std::sin(phase*25.13274f+i*.72f);
            int bars=jlimit(1,7,int(1+wave*3+kick*(5-i*.17f)));
            for(int j=0;j<bars;++j){
                g.setColour(j>4?pink:cyan.interpolatedWith(Colour(0xffc7a2ff),i/23.f));
                g.fillRect(44+i*6,293-j*3,4,2);
            }
        }
        metal(g,0,502,Colour(0xff24222f),Colour(0xff1b1924));
        g.fillRect(220,0,592,502);
        g.setColour(ice.withAlpha(.11f));g.drawHorizontalLine(351,246,786);
    }
};
