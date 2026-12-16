LaunchWarden — first launch
===========================

1) Drag "LaunchWarden" into your Applications folder (the shortcut is right next to it).

2) First launch
   (the app is not signed with a paid Apple account, so macOS blocks it once):

   - Double-click LaunchWarden once (it will be blocked), then go to
     System Settings › Privacy & Security, scroll to the bottom,
     click "Open Anyway" and confirm.

   - If it still won't open ("damaged" / "cannot be verified"):
     open the Terminal app, paste this line and press Return:

       xattr -dr com.apple.quarantine /Applications/LaunchWarden.app

   Only needed once.

3) Using it
   - The list shows every login item, launch agent, daemon and background item.
   - Click the lock button ("Read BTM Database") and enter your admin password
     to also see what System Settings › Login Items & Extensions only shows by developer name.
   - "Remove" never deletes anything: the plist is moved to
     ~/Library/Application Support/LaunchWarden/Quarantine/
   - The interface follows your system language (English, or French on a French macOS).

Requires macOS 26 (Tahoe), Apple silicon.

by blckdvc
