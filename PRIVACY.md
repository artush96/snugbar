# Privacy

Snugbar collects nothing. It connects to the internet for two things only, and only if you want them: to ask GitHub whether there is a
new version, and to load torrents. A website button opens your browser.

| What | How Snugbar uses it |
|---|---|
| Finger positions | Read while you hold the key, or all the time while **Always on** is on. It is on at the start; turn it off under Settings > Pad. Never stored. |
| Key presses | Snugbar notices that a key was pressed, to end a hold and to ignore touches while you type. It never looks at which one, except for modifier keys such as Command. When you record a shortcut in Snugbar's own window, it saves the keys you press. **Show keys** is the exception, see below. |
| Keys while Show keys is running | Only after you start **Show keys**, and with a red sign in the menu bar. Keys stay in memory until they leave the screen. If you start a recording, shortcuts, or every key if you choose that, are written with the time to `Snugbar keys.txt` in the folder you chose, as plain text. Only your Mac account can read it, but it isn't encrypted. Text you type can hold passwords in fields that aren't marked as password fields. Marked ones are never shown or written. It ends by itself after at most 4 hours, and when your Mac sleeps or is locked. |
| What is playing | Only the position and length, when you use a media time slider. Never the title. Never stored. |
| The app in front | Checked once when you press the key, to choose the layout. Never stored. |
| What you copy | Only after you turn on **clipboard history**: text with its formatting, and pictures that have no file. Copied files are saved only as links: their names and places. Their content is not saved, except the words found in images. Small pictures of images and videos are made from the original files and kept in memory only. Everything stays until your limit removes it or you delete it. Pinned copies stay until you delete them. A deleted copy can be brought back until the history window closes. When you open a picture that has no file, a temporary copy is made for the other app and removed when Snugbar quits. Copies marked as secret, and copies made in common password apps or in apps you choose, are never saved. With each copy, the name of the app in front and the time are saved, so the preview can show them. They are deleted together with the copy. |
| Your screenshots | While clipboard history is on, Snugbar watches the folder where macOS saves screenshots. It reads a new one to put it on the clipboard, and saves only a link to it. Turn off **Copy new screenshots** to stop this. |
| Words in your images | While clipboard history is on, images in it are read on this Mac, and the words are saved with the history so search can find them. This includes words in screenshots, so a password visible in one is saved too. Turn off **Find words in images** to stop this and erase them. |
| Your microphone | Never recorded. **Mic mute** changes only whether it is muted. While something is muted, its device ID and old volume are kept in the preferences. |
| Which apps use your microphone or camera | Only after you turn on **Mic and camera watch**: the app, the time, and whether you were away. For the camera it is only the app that was in front. Kept for 7, 30 or 90 days in `Watch/uses.json` beside your settings, readable only by your Mac account, not encrypted. Turning the tool off deletes it. |
| What Keep awake looks at | Only for the automatic ones you add: whether that app is open or in front, whether a screen, the charger or that drive is connected, and how busy the processor is. For a download you choose: the size and date of that file, never its content. Only your choices are saved. |
| Your camera | Only while **Mirror** is open. The picture goes straight to the screen. Nothing is saved. |
| Your mouse | Only while **Mouse** is on and a mouse is connected: wheel turns and extra buttons, to change them. Never stored. |
| Your installed apps | Listed on your Mac when you choose an app. Only the ones you pick are saved. |
| Apps and their files | Only while **Uninstaller** is on: the names, IDs and places of your installed apps are kept in `Uninstaller/apps.json`, so files of a deleted app can be found. Turning the tool off deletes it. |
| Files on your disk | Only when you start a search in **Cleaner**: names, sizes and dates in the places you chose. What was found is kept in memory only. Contents are never read. |
| Files you move to the Trash with Snugbar | Their names and places, so you can put them back. The last 20 times for each tool. Turning the tool off deletes this list. |
| Your Mac's load | Only while **Stats** is on: processor, memory, network speed, free space, battery, and the busiest programs while you look at them. Never which websites or servers. Never stored. |
| Finished downloads | Only while Snugbar's **Dock** is on: browsers tell every app on the Mac when a download is finished. Snugbar compares its folder with those in your Dock, so the icon can jump. Never stored. |
| Your calendar | Only after you allow it with the button on the card: your next meeting, while its card in the notch is open or while its widget is in the Dock. Never stored. |
| Your note in the Dock | Only what you write in the **Notes** widget, in `Dock/note.txt`. Only your Mac account can read it. It stays when you take the widget out or turn the Dock off; empty the note to erase it. |
| Background items | Only while **Background items** is on: the files that describe what starts by itself. The places of known ones are kept to notice new ones. Turning the tool off deletes them. |
| New versions | Once a day after you turn on **Look for new versions**, and when you click **Check now**: Snugbar asks GitHub for the number of the latest release. It sends no ID and nothing about you or your Mac. GitHub sees your internet address, as any website does. While the switch is on, the time and the number found are kept in the preferences. Turning it off deletes them. |
| Torrents | Only after you turn on **Torrents** and add one. Loading works directly between people: the trackers of the torrent and everyone who shares it can see your internet address, that you use Snugbar, and which torrent you load. With **Find people without a tracker**, computers of a public network see it, too. Connections to other people aren't encrypted. The list with names, folders and trackers is kept in `Torrents` beside your settings, readable only by your Mac account. Turning the tool off deletes the list, never your files. |
| Your Apple Shortcuts | Listed when you choose one. Only the one you pick is saved. |

The clipboard history is saved in `~/Library/Application Support/app.snugbar.mac/Clipboard`. Only your Mac account can read
it, but Snugbar does not encrypt it: turn on FileVault to protect it if your Mac is stolen. An app that doesn't mark a
secret can't be recognised. Turning the history off keeps what was saved; **Clear history** erases it. Backups, such as Time Machine, may still hold older versions.
**Pause saving copies** and **Skip next copy** are in the menu of the menu bar icon (two-finger tap).

Your layouts and settings are saved in `~/Library/Application Support/app.snugbar.mac/config.json`. Whether Snugbar is
on and which layout you used last are saved in its preferences. Exported files contain the
layouts you choose, including names of apps, paths of files and web addresses in them. Your home folder is written as
`~`. To remove everything, delete that folder and run
`defaults delete app.snugbar.mac`.
