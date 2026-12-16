#pragma once
struct Skin : LookAndFeel_V4 {
    const Colour ink{0xff150f22},cyan{0xff6efff4},pink{0xffff6db8},ice{0xfff6f1fa};
    static Font face(float size){
        return Font(FontOptions("DIN Alternate",size,Font::bold)).withExtraKerningFactor(.045f);
    }
    static Font ui(float size){return face(size);}
    static Font mono(float size){return face(size);}
    void legend(Graphics& g,String text,int x,int y,int w){
        label(g,text,ice,x,y,w,16,12,Justification::centredLeft);
    }
    void exportKey(Graphics& g,Rectangle<int> r,Colour tone,String text,bool ready,bool){
        g.setColour(ready?tone:ink);g.fillRoundedRectangle(r.toFloat(),6);
        label(g,text,ready?ink:ice,r.getX(),r.getY(),r.getWidth(),r.getHeight(),16);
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

    float energy=0,phase=0;
    void drawButtonBackground(Graphics& g,Button& b,const Colour& colour,bool over,bool down)override{
        auto rect=b.getLocalBounds().toFloat().reduced(1);
        auto c=b.getToggleState()?cyan:colour;
        if(down)c=c.darker(.35f);else if(over)c=c.brighter(.22f);
        if(!b.isEnabled())c=c.darker(.3f);
        g.setColour(ink);
        if(b.getName()=="core"){
            g.fillEllipse(rect);rect.reduce(4,4);
            metal(g,4,rect.getHeight(),c.brighter(.5f),c.darker(.7f));
            g.fillEllipse(rect);g.setColour(pink);g.drawEllipse(rect,2);return;
        }
        g.fillRoundedRectangle(rect,6);rect.reduce(2,2);
        metal(g,2,rect.getHeight(),c.brighter(.15f),c.darker(.2f));
        g.fillRoundedRectangle(rect,4);
        g.setColour(ice.withAlpha(.25f));g.drawHorizontalLine(3,6,b.getWidth()-6);
    }
    void drawButtonText(Graphics& g,TextButton& b,bool,bool)override{
        bool core=b.getName()=="core";
        auto c=b.getToggleState() || b.findColour(TextButton::buttonColourId)==cyan?ink:ice;
        if(core){
            g.setColour(ice);
            if(b.getButtonText()=="Stop")g.fillRoundedRectangle(37,23,14,14,2);
            else g.fillEllipse(37,23,14,14);
        }
        label(g,b.getButtonText().toUpperCase(),c.withAlpha(b.isEnabled()?1.f:.65f),0,core?14:0,b.getWidth(),b.getHeight(),16);
    }
    void speaker(Graphics& g,float level){
        const float x=110,y=171;
        auto disc=[&](float radius,unsigned top,unsigned bottom){
            metal(g,y-radius,2*radius,Colour(top),Colour(bottom));
            g.fillEllipse(x-radius,y-radius,2*radius,2*radius);
        };
        disc(101,0xffffb9dd,0xff78366e);
        disc(98,0xff372447,0xff120d21);
        disc(93,0xffad6aac,0xff3d275b);
        disc(89,0xff171124,0xff443452);
        for(int i=0;i<72;++i){
            float a=i*MathConstants<float>::twoPi/72;
            float dx=std::sin(a),dy=-std::cos(a);
            g.setColour(i<level*72?(i>60?pink:cyan):Colour(0xff655373));
            g.drawLine(x+78*dx,y+78*dy,x+86*dx,y+86*dy,3);
        }
        disc(75,0xff96fff9,0xff238ca3);
        disc(72,0xff21172f,0xff58326b);
        for(int i=0;i<5;++i){
            float radius=51+4*i;
            g.setColour(i%2?pink.withAlpha(.65f):cyan.withAlpha(.5f+.45f*level));
            g.drawEllipse(x-radius,y-radius,2*radius,2*radius,1.5f);
        }
        disc(49,0xffdb81ce,0xff31233e);
    }
    void logo(Graphics& g){
        Graphics::ScopedSaveState save(g);
        g.addTransform(AffineTransform::shear(-.18f,0));
        auto font=Font(FontOptions("Impact",34,Font::plain)).withExtraKerningFactor(.025f);
        g.setFont(font);
        for(int i:{3,1,0}){
            g.setColour(i==3?cyan:i==1?ice:ink);
            g.drawFittedText("PLAYNTAKE",15+i,10+i,196,40,Justification::centred,1);
        }
    }
    void flames(Graphics& g){
        // Flowing silhouettes with a dark keyline and a second turquoise core.
        for(int i=0;i<11;++i){
            float x=5+i*73.f;
            float h=i<3?float(125+(i%2)*24):float(44+((i*17)%18));
            Path f;
            f.startNewSubPath(0,0);
            f.cubicTo(4,-29,36,-26,14,-63);
            f.cubicTo(37,-55,23,-34,33,-29);
            f.cubicTo(49,-51,9,-65,56,-100);
            f.cubicTo(29,-62,86,-66,52,-24);
            f.cubicTo(66,-27,64,-45,72,-46);
            f.cubicTo(66,-26,78,-16,75,0);
            f.closeSubPath();
            auto t=AffineTransform::scale(1,h/100).translated(x,498);
            g.setColour(ink);g.strokePath(f,PathStrokeType(4),t);
            metal(g,498-h,h,Colour(0xffadffff),Colour(0xff148bea));g.fillPath(f,t);
            auto inner=AffineTransform::scale(.67f,h/165).translated(x+11,498);
            g.setColour(Colour(0xff29449b));g.fillPath(f,inner);
            g.setColour(cyan);g.fillPath(f,AffineTransform::scale(.4f,h/260).translated(x+21,498));
        }
    }

    void chassis(Graphics& g,float level){
        metal(g,0,502,Colour(0xffffb6d5),Colour(0xff7a386f));g.fillAll();
        metal(g,4,493,Colour(0xffff85bc),Colour(0xffb24888));g.fillRoundedRectangle(4,4,804,494,12);
        g.setColour(ink);g.fillRoundedRectangle(208,12,592,422,12);
        metal(g,15,416,Colour(0xff463651),Colour(0xff241a33));g.fillRoundedRectangle(211,15,586,416,10);
        logo(g);label(g,"S A M P L E R   /   0 2",ink,10,48,195,17,12);
        for(int i=0;i<3;++i){
            Path cable;
            cable.startNewSubPath(49+i*15,251);
            cable.cubicTo(53+i*15,315,110+i*8,269,126+i*12,319);
            g.setColour(ink);g.strokePath(cable,PathStrokeType(9));
            g.setColour(i==1?pink:cyan);g.strokePath(cable,PathStrokeType(3));
        }
        speaker(g,level);
        g.setColour(ink);g.fillRoundedRectangle(25,304,163,40,6);
        for(int i=0;i<14;++i){
            g.setColour(Colour(0xff584368));g.fillRoundedRectangle(33+11*i,310,5,28,2);
        }
        flames(g);
        for(int x:{12,800})for(int y:{12,490}){
            g.setColour(ink);g.fillEllipse(x-5,y-5,10,10);
            g.setColour(Colour(0xffcfb3d2));g.fillEllipse(x-3,y-4,6,6);
            g.setColour(ink);g.drawLine(x-2,y+1,x+2,y-3,1);
        }
    }
};
