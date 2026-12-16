$(shell mkdir -p build)
M=JUCE/modules
FLAGS=-std=c++17 -O2 -mmacosx-version-min=14.2 -I$(M) -I$(M)/juce_audio_processors/format_types/VST3_SDK -include Config.h -fvisibility=hidden
MODULES=dsp core events data_structures graphics gui_basics gui_extra audio_basics audio_formats audio_processors audio_plugin_client
OBJ=$(addprefix build/,$(addsuffix .o,$(MODULES))) build/hb.o build/sheen.o build/time.o build/main.o
B=build/PlayNTake.vst3/Contents
all: helper $(B)/MacOS/PlayNTake
build/%.o: Config.h
	clang++ $(FLAGS) -c $(M)/juce_$*/juce_$*.mm -o $@
build/audio_plugin_client.o: $(M)/juce_audio_plugin_client/juce_audio_plugin_client_VST3.mm Config.h
	clang++ $(FLAGS) -c $< -o $@
build/hb.o: $(M)/juce_graphics/juce_graphics_Harfbuzz.cpp
	clang++ $(FLAGS) -c $< -o $@
build/sheen.o: $(M)/juce_graphics/juce_graphics_Sheenbidi.c
	clang -mmacosx-version-min=14.2 -O2 -I$(M) -include Config.h -c $< -o $@
build/time.o: $(M)/juce_core/juce_core_CompilationTime.cpp
	clang++ $(FLAGS) -c $< -o $@
build/main.o: Main.mm EditorTools.h Audition.h Sources.h Edits.h MidiExport.h Harmony.h Classic.h Skin.h Bridge.h History.h Config.h
	clang++ $(FLAGS) -fobjc-arc -c $< -o $@
$(B)/MacOS/PlayNTake: $(OBJ) Info.plist
	mkdir -p $(B)/MacOS
	cp Info.plist $(B)
	clang++ -bundle -mmacosx-version-min=14.2 $(OBJ) $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -o $@
	codesign --force --sign - build/PlayNTake.vst3
test: $(filter-out build/main.o build/audio_plugin_client.o,$(OBJ))
	clang++ $(FLAGS) -fobjc-arc -DTEST_TAKE Test.mm $^ $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -o build/test
	./build/test
helper: Capture.mm Sources.h Bridge.h Capture.plist
	mkdir -p "build/PlayNTake Capture.app/Contents/MacOS"
	cp Capture.plist "build/PlayNTake Capture.app/Contents/Info.plist"
	clang++ -O2 -std=c++17 -mmacosx-version-min=14.2 -fobjc-arc Capture.mm -framework CoreAudio -framework Cocoa -o "build/PlayNTake Capture.app/Contents/MacOS/PlayNTake Capture"
	codesign --force --sign - "build/PlayNTake Capture.app"
probe: $(filter-out build/main.o build/audio_plugin_client.o,$(OBJ))
	clang++ $(FLAGS) -fobjc-arc -DTEST_TAKE Probe.mm $^ $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -o build/probe
preview: $(filter-out build/main.o build/audio_plugin_client.o,$(OBJ))
	clang++ $(FLAGS) -fobjc-arc -DTEST_TAKE -DDESIGN_PREVIEW Preview.mm $^ $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -framework ImageIO -o build/preview
timing: $(filter-out build/main.o build/audio_plugin_client.o,$(OBJ))
	clang++ $(FLAGS) -fobjc-arc -DTEST_TAKE Timing.mm $^ $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -o build/timing
apptest: $(filter-out build/main.o build/audio_plugin_client.o,$(OBJ))
	clang++ $(FLAGS) -fobjc-arc -DTEST_TAKE AppTest.mm $^ $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -o build/apptest
classic: $(filter-out build/main.o build/audio_plugin_client.o,$(OBJ))
	clang++ $(FLAGS) -fobjc-arc -DTEST_TAKE -DCLASSIC_SKIN Preview.mm $^ $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -framework ImageIO -o build/classic
editor: $(filter-out build/main.o build/audio_plugin_client.o,$(OBJ))
	clang++ $(FLAGS) -fobjc-arc -DTEST_TAKE -DEDITOR_SHOT Preview.mm $^ $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -framework ImageIO -o build/editor

# Standalone menu bar app. Uses output only for preview.
standalone: helper $(filter-out build/main.o build/audio_plugin_client.o,$(OBJ)) build/audio_devices.o
	mkdir -p build/PlayNTake.app/Contents/MacOS
	cp Desktop.plist build/PlayNTake.app/Contents/Info.plist
	mkdir -p build/PlayNTake.app/Contents/Helpers
	ditto "build/PlayNTake Capture.app" "build/PlayNTake.app/Contents/Helpers/PlayNTake Capture.app"
	clang++ $(FLAGS) -fobjc-arc -DPNT_APP Desktop.mm $(filter %.o,$^) $(addprefix -framework ,Cocoa CoreAudio CoreMIDI AudioToolbox AudioUnit Accelerate QuartzCore IOKit WebKit Security CoreMedia CoreVideo Metal MetalKit OpenGL DiscRecording Carbon CoreImage UniformTypeIdentifiers) -o build/PlayNTake.app/Contents/MacOS/PlayNTake
	codesign --force --sign - build/PlayNTake.app
