// Included inside Panel. Keep the editor's file actions together.
TextButton favorite{"Favorite"},finder{"Finder"},more{"..."};
std::unique_ptr<FileChooser> folderChooser;
uint32 savedUntil=0;
void chooseFolder(){
    folderChooser=std::make_unique<FileChooser>("Choose PlayNTake save folder",Recorder::folder());
    folderChooser->launchAsync(FileBrowserComponent::openMode|FileBrowserComponent::canSelectDirectories,
        [safe=Component::SafePointer<Panel>(this)](const FileChooser& chooser){
            if(!safe)return;
            auto dir=chooser.getResult();
            if(!dir.isDirectory())return;
            if(!dir.hasWriteAccess()){safe->p.error="Choose a writable folder";return;}
            auto settings=[[NSUserDefaults alloc] initWithSuiteName:@"audio.playntake.storage"];
            [settings setObject:[NSString stringWithUTF8String:dir.getFullPathName().toRawUTF8()] forKey:@"folder"];
            safe->p.error.clear();
        });
}
void showTools(){
    PopupMenu menu;
    menu.addItem(1,"Undo edit    ⌘Z",editable() && !undoStack.empty());
    menu.addItem(2,"Fit selection    F",editable() && selected);
    menu.addItem(3,"Select all    ⌘A",editable());
    menu.addItem(4,"Clear selection    Esc",editable() && selected);
    menu.addSeparator();
    menu.addItem(5,"Choose save folder...",!r.writer && !pending && !favoriteJob.valid());
    menu.addItem(6,"Open save folder");
    menu.addItem(7,"Open Favorites");
    menu.showMenuAsync(PopupMenu::Options().withTargetComponent(&more),
        [safe=Component::SafePointer<Panel>(this)](int id){
            if(!safe || !id)return;
            if(id==1)safe->undoEdit();
            if(id==2)safe->keyPressed(KeyPress('F'));
            if(id==3)safe->keyPressed(KeyPress('A',ModifierKeys::commandModifier,0));
            if(id==4)safe->keyPressed(KeyPress(KeyPress::escapeKey));
            if(id==5)safe->chooseFolder();
            if(id==6 || id==7){
                auto dir=Recorder::folder();
                if(id==7)dir=dir.getChildFile("Favorites");
                if(dir.createDirectory().failed() || !dir.startAsProcess())safe->p.error="Could not open folder";
            }
        });
}
void setupTools(){
    for(auto* b:{&favorite,&finder,&more}){
        addAndMakeVisible(b);
        b->setWantsKeyboardFocus(false);
    }
    favorite.setBounds(588,457,86,30);
    finder.setBounds(680,457,68,30);
    more.setBounds(754,457,32,30);
    favorite.setTooltip("Save the selection or full clip as a WAV in Favorites");
    finder.setTooltip("Reveal the original file, last saved WAV or save folder in Finder");
    more.setTooltip("Edit commands and save folders");
    favorite.onClick=[this]{saveFavorite();};
    finder.onClick=[this]{
        auto target=finderTarget();
        if(target.existsAsFile())target.revealToUser();
        else if(target.createDirectory().failed() || !target.startAsProcess())p.error="Could not open folder";
    };
    more.onClick=[this]{showTools();};
}
