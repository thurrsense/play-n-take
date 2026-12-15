#pragma once
inline File writeNotes(const harmony::Result& result){
    if(result.frames.empty())return {};
    int bpm=result.bpm?result.bpm:120;
    MidiMessageSequence seq;
    seq.addEvent(MidiMessage::tempoMetaEvent(60000000/bpm));
    std::array<bool,128> held{};
    bool any=false;
    for(size_t i=0;i<=result.frames.size();++i){
        std::array<bool,128> next{};
        if(i<result.frames.size())for(int m:result.frames[i].midi)next[m]=true;
        double tick=std::round(i*result.duration/result.frames.size()*960*bpm/60.);
        for(int m=0;m<128;++m)if(held[m]!=next[m]){
            auto event=next[m]?MidiMessage::noteOn(1,m,(uint8)96):MidiMessage::noteOff(1,m);
            seq.addEvent(event,tick);
            any=true;
        }
        held=next;
    }
    if(!any)return {};
    MidiFile midi;midi.setTicksPerQuarterNote(960);midi.addTrack(seq);
    auto path=Recorder::newFile();
    if(path==File())return {};
    path=path.withFileExtension("mid");
    auto out=path.createOutputStream();
    if(out && midi.writeTo(*out,0)){out->flush();if(out->getStatus().wasOk())return path;}
    out.reset();path.deleteFile();return {};
}
