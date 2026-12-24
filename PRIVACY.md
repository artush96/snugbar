# Privacy

ZonePad collects nothing and has no code that connects to the internet. A website button opens your browser.

| What | How ZonePad uses it |
|---|---|
| Finger positions | Read while you hold the key, or all the time if you turn on **Always on**. Never stored. |
| Key presses | ZonePad notices that a key was pressed, to end a hold and to ignore touches while you type. It never looks at which one. When you record a shortcut in ZonePad's own window, it saves the keys you press. |
| What is playing | Only the position and length, when you use a media time slider. Never the title. Never stored. |
| The app in front | Checked once when you press the key, to choose the layout. Never stored. |
| Your installed apps | Listed on your Mac when you choose an app. Only the ones you pick are saved. |
| Your Apple Shortcuts | Listed when you choose one. Only the one you pick is saved. |

Your layouts and settings are saved in `~/Library/Application Support/app.zonepad.mac/config.json`. Whether ZonePad is
on and which layout you used last are saved in its preferences. Exported files contain the
layouts you choose, including names of apps, paths of files and web addresses in them. Your home folder is written as
`~`. To remove everything, delete that folder and run
`defaults delete app.zonepad.mac`.
