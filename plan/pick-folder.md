# Ask for a folder from code

`Tina4PickFile` opens the system's file chooser from an app's own action. A folder could only be asked for by `<input type="file" directory>`, which
fires `onchange` on that element. An app with a button of its own had no call for it.

- [x] `Tina4PickFolder` on macOS, Windows and Linux: the whole path, or '' when it was cancelled. The pickers were there already.
- [x] `Tina4SetPickFolderHandler`, so a test can choose without a dialog
- [x] Windows gives the path as UTF-8, as `Tina4PickFile` does. It came in the system's code page, which loses letters outside it.
- [x] `tests/test_textedit.pas`: no picker, a picker, and the file picker left alone

Not checked: a person choosing a folder in the real dialog on Windows and Linux.
