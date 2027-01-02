# Connecting your phone to the player

**Upgrading to app verification.** Update both apps. Existing certified phones keep working. Before disconnecting your certified Android phone, [set an owner PIN on the player](direct-approval.md#set-the-owner-pin-once) if you want to approve new phones without a PC. Keep the existing Bluetooth bond and saved music. Follow the first-connection steps once per new phone or Watch. Existing remotes can stay connected when using **Add phone**. An older address-only or key-only approval stays listed under **Show saved controllers** until verified or removed. It cannot grant access by itself. If you intentionally reinstalled Remote and see a key-change warning, revoke only that old entry on the player, then repeat setup. For an unexpected warning, stop and check which app and player you opened.

The [privacy build](privacy-and-security.md) advertises the service without the player's Bluetooth name. A new result can appear as **Player** or use a name remembered by your phone. If unsure, cancel setup. Check matching Bluetooth codes during pairing before approving a device on the player.

**Open Remote on an approved phone.** Leave Bluetooth on and phone control enabled on your player. Remote reconnects to the saved player on launch and when you return to it. Music stays in the existing player app. Everyday control uses Bluetooth with no Wi-Fi, hotspot or internet dependency.

**Use more than one player.** In DAP Remote, open **Setup → Choose another player**. Leave Bluetooth on and run DAP Companion on the other player. Your current player stays connected while the phone searches. Select a result to move the controls, or tap **Stay with** to cancel. A new player still needs pairing, installation verification and local approval on that player. The phone remembers the last approved player for automatic reconnection. Switching controls does not move the music or stop playback on the first player.

**If your saved player is away.** In Remote 44 or later, tap **Choose another player** from the disconnected Player, Library, Queue or Setup screen. The phone searches for about ten seconds. It waits for you to choose a result, even if it finds only one. A new player still needs pairing and approval.

**During automatic reconnection**, the same button appears while the phone waits for your saved player. The phone keeps trying it on the original schedule. **Keep waiting for** closes the search. **Cancel connection** also stops automatic reconnection until you connect again. If the saved player returns during the search, its connection takes priority and the other choices disappear. During a direct retry the chooser may be unavailable briefly.

**If you leave the list open**, Remote 45 clears the other choices one minute after a successful search ends. Tap **Search again** to see which players are still nearby. Your current player stays connected or keeps its place in the saved connection attempt. The phone does not run more searches on its own.

**Give a player a name on your phone.** In Remote 44 or later, connect to an approved player and open **Setup → Name this player**. Enter up to 32 characters, such as “Pocket” or “Desk”, and tap **Save**. The name works offline on this phone. It appears on Player, when reconnecting and beside recognized devices in search. To undo it, connect to that player and choose **Setup → Edit player name → Use Bluetooth name**. Each phone has its own names. The player's Bluetooth name and the other remotes stay the same.

**If two players have the same name**, compare the short codes beside **Stay with**, **Keep waiting for** and **Switch to**. These labels help you distinguish devices on this phone. Use the separate pairing and approval codes to confirm identity. If two results also share an ending, the number distinguishes them for that search. **Used before** means the phone remembers a previous connection. The player still decides whether to grant access. If you are unsure which player to choose, close the search.

**If the search fails in Remote 44 or later.** **No players found** means the search finished without a match. **Companion unavailable** means the connection reached a device but Remote could not open the required Bluetooth service. Bring the player near the phone, check Bluetooth on both and open DAP Companion to check phone control. Tap **Search again** on the phone. To go back to a previously verified player, use **Connect to** with its name if offered. You can leave the existing pairings in place.

**Use more than one remote.** With the shared-control Companion, open Remote on each approved phone or Watch. Leave the first one connected. Check the connection count in Companion and wait for the current track and level on each remote. If two actions overlap, the player may be busy. Wait for a fresh reading before acting again. Disconnecting one remote leaves others connected. With **Add phone**, the player handles one new approval at a time. Existing remotes can stay connected. The separate computer and sign-in methods require an idle player.

Once phone control is ready, press **Home** or **Back**, or choose **Keep running in background** to close the Companion window. Home keeps an open settings panel or phone request available for your return. The Bluetooth service has its own notification. You can turn the display off. Avoid swiping Companion away in Recents on DX340. Its firmware has stopped the service and removed optional browsing access after a swipe.

| What happened | How to reconnect |
| --- | --- |
| You left Companion with Home, Back or its background button | Open Remote. Leave the player in your bag. |
| You turned off Bluetooth on the player | Turn it back on. Companion becomes available again while its service is running. On Android with Remote 46 or later, a saved connection can return while you use another app. |
| Companion says **Restoring phone control** | Leave Bluetooth on. Companion will try again automatically. You can close its window. |
| Companion says **Bluetooth needs a restart** | Reopen Companion once after a temporary failure. If the message remains, tap **Restart phone control** and then Connect on the phone. |
| Remote shows **Reconnecting** | Give it a moment. Remote retries by itself. If you cancel, tap **Connect** when you want control again. |
| Remote shows **Waiting for DX340** | Keep Bluetooth and phone control on. On Android with Remote 46 or later, you can go to Home. The running connection service waits for your saved player, even after several minutes. If the phone shows **Keep Remote open**, leave Remote visible for this last wait. |
| Android stopped Remote or you force-stopped it | Open Remote once to restart the saved connection. **Cancel connection** and **Disconnect** still require a deliberate Connect. |
| Remote was in the background when the connection broke | On Android, check the **DAP Remote** notification. If it says **Waiting for your player**, bring the player nearby and leave the screen off. If the wait ended, open Remote once. Leave the player asleep unless Companion stopped. |
| The player stopped the app | Reopen Companion once. If it says **Phone control will resume when Bluetooth is on**, you can press Back. Turn Bluetooth on and open Remote on the phone. If you previously chose Disconnect, tap **Connect**. |
| You chose **Disconnect** or **Cancel connection** on the phone | Tap the saved player’s **Connect** button to start again. Your approval is retained. |
| You chose **Stop phone control** in the player notification or **Stop Bluetooth remote** in Advanced | Choose **Enable phone control** on the player. Stopping is remembered across launches. |
| The player rebooted | Open Companion once. For future restarts there is an optional **Resume phone control after restarting the player** checkbox under **Manage permissions and startup**. Its boot behavior depends on firmware and still needs physical testing. |

None of these steps needs a new pairing window for an approved, bonded phone. Recovery discards pending commands. Check the current track before trying an interrupted action again. If another approved phone changed the music app, check **Player → Music app** as well.

## First setup

**Companion on the player** shows the connection and the next step. Under **More options** you can review saved controllers, adjust permissions, manage browsing and use a computer certificate. To close the screen while leaving Bluetooth ready, use Back from the main screen. When connected you can also tap **Keep running in background**. Avoid swiping the app away.

### iPhone without a computer

**Android phones use these same steps.** Keep the Bluetooth pairings you have. Keep existing remotes connected if you like. If this is a new player, [set an owner PIN once](direct-approval.md#set-the-owner-pin-once).

1. In DAP Companion on the player, tap **Add phone**. Enter your existing **owner PIN** on the player.
2. Within one minute, tap **Connect** in DAP Remote on the phone. Pick the intended player if asked. If Bluetooth asks to pair, only accept matching system numbers.
3. Compare all **eight digits** shown in the two apps, including any leading zeros. Tap **Codes match** on the player only when all eight match. Otherwise tap **Codes don’t match** and stop. Keep both apps open until Player appears.

Each phone or compatible Watch needs its own approval. Approved devices can reconnect together. Future connections check the saved installation key automatically. See [what this proves](privacy-and-security.md#on-player-approval).

**Already on Remote 42?** iPhone may still say **Verify Remote once** and refer to a computer. Tap **Connect to DX340**. An older Android build may ask you to tap **Verify this app**. Follow the updated player’s comparison screen even if the older phone asks you to type the digits. An older Companion with a number field still uses a typed code.

**Owner PIN paused** shows the wait remaining. Let it finish. Use the private PIN chosen on this player. The Bluetooth pairing numbers and the eight digits from DAP Remote are separate checks. After three incorrect PIN entries the wait is one minute. Further failures increase the wait to five minutes, 15 minutes and then an hour. Updating keeps the delay and saved approvals.

**Can’t find Add phone?** Wait for any pending Bluetooth handshake to finish. Check for a setup in progress, a PIN delay, a full controller list or a waiting certificate request. Enable phone control and Bluetooth if needed. Leave any unexpected request alone. Do not remove an existing approval or reset the player to troubleshoot.

On Android, **Connect** for a new phone shares [Android app verification](direct-approval.md) over Bluetooth. You can also [test an already approved Android phone](direct-approval.md#test-with-your-current-phone) without replacing it. In a configured development build, [sign-in and encrypted file recovery](account-recovery.md) are under **More options**.

### Apple Watch without a computer

For [Watch build 16](apple-watch.md#first-connection), keep the iPhone connected and leave Bluetooth paired. Choose **Add phone** on the player, enter your PIN there and tap **Connect** on the Watch. Approve only if the same eight digits appear on the Watch and the player. Wait for the controls on the Watch and check the connected count on the player. The Watch and phone each keep their own approval.

### Computer certificate setup

1. Open Companion and enable Bluetooth. Follow [the offline setup guide](offline-installation-certificates.md) to trust your signing computer. Keep its private key on the computer. If needed, open **More options → Manage permissions and startup** to grant playback access. Disconnect any current controller before adding a new phone.
2. Open **More options → Use a computer certificate** when available. Otherwise choose **Set up first phone** or **Set up a new phone**. Tap **Enable phone control** first if shown.
3. On the phone, open Remote and tap **Connect** from Player or Setup. Allow Bluetooth or Nearby Devices access. Choose the intended player if a list appears.
4. If you see **Connecting** but no Bluetooth prompt, swipe down on the player and on any Android phone. Open **Pairing request** in the notifications. On iPhone, check the system prompt. Confirm only matching codes. Contacts and call history are unnecessary.
5. When Remote shows **Installation ID**, [save and sign the request on your computer](offline-installation-certificates.md#2-certify-one-phone-or-watch). Transfer the public files over USB. In Companion choose **Import installation certificate**. The first setup window has closed. Choose **Reopen phone setup** and **Reconnect for approval** in Remote.
6. Read the eight digits in **Remote**. Under **Phone request** on the player, check the device, enter those digits including leading zeros, then tap **Approve**. These digits are separate from the system pairing prompt. Never enter a number from an unfamiliar app. Choose **Decline and close setup** for an unexpected request.
7. Remote checks approval automatically. Player opens the controls directly. If you started on Setup, choose **Open Player**. After three wrong entries, expiry or a new connection, start setup again and use the new code. The accepted certificate is retained.

If the window expires, reopen phone setup on the player and retry **Connect** if needed. A system bond and Companion approval are separate. For iPhone, see [personal installation without the App Store](iphone-without-app-store.md).

## Browsing and playback

**Music** opens the folders under Internal storage → Music. To reread the folder you’re in, tap the circular arrow **Reload folder** beside its title. This returns to the first row and keeps the Back button. Tap **Music** at the top to start from Internal storage → Music again. Neither action starts a song. **Apple Music** starts with the playlists downloaded on the player. Switch between them at the top of **Library**. The phone waits for the player to confirm the selected source. Companion remembers the music app you last chose from an approved phone. If Companion restarts, it tries that app first if it is still available. Choosing an app or reconnecting does not start a song.

**If Bluetooth drops in a Music folder**, leave Remote on **Library**. During an automatic retry the checked songs stay in place and are temporarily unavailable. The × beside **Reconnecting** cancels the connection. Once the same folder returns, tap a song to play it. Remote clears the search and drops any tap made during the interruption.

**If the phone was asleep**, Android Remote 46 can already be connected when you return. Open Remote to use the controls. If the phone stopped waiting, opening the app retries the saved connection. If **Connect** stays on screen, tap it once.

**If the list starts halfway through a folder**, tap **Show entire folder**. Remote reads the first page of that same folder. Keep scrolling to load more songs. If the list is empty, tap **Open Music folders**. You can also tap **Library** again on an empty or expired Music page to return to the shared Music folder. None of these steps starts playback.

**Go straight to local folders.** Tap **Player → Music folders**. Even from Apple Music, this opens the Music folder you granted to Companion without first waking Apple Music. Browsing keeps the display off. Choosing a file may wake the player to find it in Mango. If the shortcut is missing, check **Choose Music folder** below. On an older phone build, select **Mango Player** in **Music app** first, then open **Library**.

If Mango opens on the album you last used, Companion 127 checks that folder first. Leave the DX340 alone while it finds the file. For a song already in **Queue**, use the search icon there to play it with the display off.

**Find a long title.** Tap the song name on **Player** to see the full title, artist and album. Tap **Done** to return to the controls. Use the refresh icon at the top if you need to check the latest player state.

**Find a folder or song by name.** In **Music**, tap the magnifying glass. Type part of the artist folder, album folder or file name. Remote checks only the folder you have open. Open a matching folder to search inside it. Your query stays on the phone. If the count says more names remain, scroll toward the end to keep checking or tap **Search further in this folder**. A tap on a song starts playback. The keyboard’s Search button only hides the keyboard. Tap **×** to leave search and see the whole folder again.

**Go straight to downloaded playlists.** Tap **Player → Playlists**. Remote waits for Apple Music to be selected. A fresh read can wake the player. When the same downloaded playlist list is still open and valid, Remote 67 returns to it locally. To check for changes, tap **Playlists** inside Library. To return to an open album, song list or playlist detail, tap **Library** instead. Choosing just an app name under **Music app** switches control without opening a library or starting a track.

**For a Mango playlist**, open **Library** and choose **Music**. When both apps are available, tap the three dots next to **Apple Music**. With Mango alone, choose **Mango categories**. If the player offers **Playlists · assisted**, selecting it opens Mango on the player. If Mango has no saved playlists, browse **Music** for your files. **Play from start** and **Shuffle** are currently available only on supported downloaded Apple Music playlists.

### One-time choices on the player

Open **Companion → More options → Manage browsing**. You can leave these options on and close the Companion window.

1. Tap **Choose Music folder** and grant access to **Internal storage → Music**. Companion keeps read access only. Remote can now list these folders with the display off. The menu beside **Music** still opens Mango categories.
2. Enable optional Mango browsing to play a WAV or FLAC through Mango. Enable optional Apple Music browsing for downloaded music. Use **Open Accessibility settings** to grant only the corresponding services. **Version not verified** means the installed version needs separate testing. The current Apple layout was checked on 7.1.0 (1635) in English.
3. To play files or browse Apple Music without reaching for the DX340, choose **Let the phone wake this player for music**. A request may light the screen, dismiss a swipe-only screen and bring the music app forward. A secure lock or a prompt in the music app can still require you. Ordinary reconnection and listing the chosen Music folder do not need this.
4. For images, choose **Show Apple Music cover previews on the phone**. On this DX340, Companion temporarily captures the visible screen, checks the Apple Music layout and sends small cover crops to the approved phone. It does not save a screen image. Leave this option off for text-only library browsing.

### Open downloaded music from the phone

1. Tap **Library → Apple Music**. If Apple Music is already selected, tap **Library** once. Playlists opens first on a new visit. A list you were using may still be open.
2. Wait for **Starting Apple Music…** or **Opening Playlists…** to finish. If Apple Music was closed, **Choose a song** also opens Library. On the tested DX340 a cold start took [about 12 seconds](test-results/2026-12-19-apple-library.md#returning-to-a-list). You can leave it in your bag. There is no need to start playback on the player first.
3. Tap a song once in **Songs**, an album or a playlist. If the display went to sleep, the phone can wake the player and check the row again. Keep Remote open while **Finding your selection…** or **Checking songs…** is visible. The count shows how far the player has checked toward the song you tapped. If **Song unchanged** appears, wait for **Tap a song to continue**, then tap your song once. After a long scroll, checking an earlier song [took about 7–9 seconds on the Pixel](test-results/2026-12-19-apple-library.md#returning-to-a-song-just-beyond-the-first-screen). Other songs can take longer.
4. If you see **List changed**, tap **Reload Albums** or the section shown above the songs. On smaller layouts, use the circular arrow. If the page is empty, tap **Open Albums** or the section shown. You can also tap the selected **Library** tab again. Choose the album and song from the new list. Reloading never repeats an earlier Play command.

**Start a playlist.** In **Playlists**, open a downloaded playlist. Choose **Play from start** for the first song in order or **Shuffle** to let Apple Music mix the playlist. To go back to the original order, choose **Play from start** again. The two buttons appear together when Companion can verify both controls on the player. **Play first song** on another screen selects just that row. Tap any individual song to start there.

If Apple Music briefly shows an empty playlist after a song starts, the phone may keep the rows in view. On your next choice it checks the playlist again before it plays anything. If it cannot confirm the same songs, open the playlist again. You do not need to press Add Music.

**Return to the playlist controls.** After scrolling, tap the up arrow beside the playlist title. This brings the first songs and both buttons back on your phone. Tap a button to start music. After a long scroll, allow a few seconds for the player to check the playlist. If the list has changed, tap **Reload Playlists**, open the playlist again and choose what to play.

**Clear a search on iPhone.** Tap the × in the search field to remove the current query. In Queue and Music folders you can enter another name immediately. Tap **Cancel** to leave search.

**Find a song without scrolling.** Tap **Songs** and type a title or artist. If you’ve scrolled down, tap the magnifying glass at the top to bring back the field and keyboard. Matches from the phone’s loaded rows appear as you type. Tap **Search downloads** or the keyboard’s **Search** key to send the text over Bluetooth to Apple Music’s own Downloaded Songs list. This works offline on the tested English version. Tap a result to play or **All songs** to clear the player’s filter. The phone’s × only clears your typing. Only supported Songs screens offer the player search. Other lists filter the rows already loaded.

**Changing your search.** If the phone is still finding a row, editing the text cancels the pending choice. Tap **Search downloads** to check the new text. For songs far back in a long list, this can be quicker than waiting for the player to scroll. If playback has already started, use **Pause**.

**If Bluetooth drops while Library opens**, stay on Library. When Remote reconnects, tap the large button to open the section again. For example, **Open Songs** starts with all downloaded songs. Enter your search again if you still want it. The phone won’t repeat the previous search or start a song by itself. If the tabs disappear, look under **Other downloads** to switch sections. For example, tap **Songs** to go there directly from an expired Albums screen. At large text sizes, tap the information icon to read the full message. If Apple Music asks for attention on the player, handle that notice before trying again.

If the display went off in the middle of a request, try **Library** again. Unlock the player if it still asks you to. A secure lock or an Apple Music prompt requires attention on the player.

Remote can return to Downloaded from Now Playing, Queue or Lyrics on a recognized screen. On the [tested DX340](test-results/2026-12-24-physical-offline-media.md#return-from-lyrics-to-downloaded-songs) the phone can request Songs even if Apple Music left the Lyrics button selected on a song without words. A return through several screens can take a few seconds.

If you left Apple Music partway down Recently Added, give Remote a few seconds to find Downloaded. The song list can arrive before new artwork. If **Open Playlists** or **Open Songs** appears after a long scroll, tap it once to continue from the current position.

**If the connection drops after you tap a song**, check the title and Pause or Play control at the bottom when the phone reconnects. The song may have started even if the phone missed the reply. If the right song is playing, leave it playing. To choose another, tap **Open Albums** or the section shown and select from the new list. Dimmed rows have expired. Remote never repeats the interrupted song selection.

If you see **The song may already be playing**, check the song and progress on **Player** first. Apple Music received the tap, but Remote could not check the updated list. Tap **Library** to get a fresh list. The earlier tap will not be sent again.

The player still needs your attention for a secure lock, a region or sign-in prompt, or a screen the app cannot verify. A working Play button on the phone only confirms the separate session controls are available.

### Browse once, reuse covers offline

**Phone build 26 and Watch build 14 with the matching Companion.** Each remote keeps its own images. Browsing on a Pixel leaves a new iPhone's cache empty. Start with **Player** and **Queue** to see the pictures the source shares over Bluetooth. Open a playlist to let Remote remember a picture from that list if its own cover is missing. An Apple Music Library visit can wake the player. The playlist picture belongs to the list, so individual songs can still have a music note. Album tracks keep their numbers beside the verified album art.

**Away from the player.** After a successful connection with the new build, **Last track** can show the last verified cover. A different saved player, a missing file or an older unverified cache leaves the picture blank. The controls stay unavailable until the player reconnects. See the [cover checks and remaining device tests](test-results/2026-12-28-cover-recovery.md).

**With the player asleep**, start with **Queue** or **Music folders** on Remote 14 and the matching Companion. Queue can show the pictures the source shares for the current list. Music folders show embedded FLAC and WAV covers. An ordinary M4A file in the shared Music folder can also show its embedded picture. Its row stays unavailable for playback. This does not give Companion access to Apple Music downloads. Folders use the first playable track or, if none is present, the first M4A directly inside. Open an artist or nested album folder in Music once and go back. From Remote 16, a folder with no direct cover can reuse a picture from the first page you opened, even after restarting. The player, parent path and folder listing must still match. A folder with no suitable picture, an unillustrated WAV or an unavailable source image can still show a folder or note. Scrolling loads more rows automatically.

If a list shows pictures once and the next visit has gaps, Remote can reuse verified pictures for matching rows. From build 17 a late picture can fill an Apple Music tile or open playlist header without moving the rows. Keep the same list open while it arrives. A song with the same title in a different queue, a reordered playlist or a different recording may still need its own picture. An album cover on the Player screen does not guarantee artwork for each Library entry.

**Returning to Songs.** Remote 20 can recognize saved covers after the search field scrolls away, including after clearing a search. It checks the player, section, order, titles, credits and overlapping pages before reusing an unnumbered picture. A different list or an uncertain match can still show a music note. This feature does not trigger a search or a new read from Apple Music.

**Add a picture from this phone.** In Remote 18, press and hold a blank cover in **Library**. Tap **Choose image**, select a local JPEG or PNG up to 8 MB, check the preview and tap **Save cover**. Hold that cover again to change or remove it. Remote keeps a square 96-pixel preview on this phone only. The original picture, music tags and player stay unchanged. A cover supplied by the player takes priority.

This works on identifiable Music folders and playable files, Apple Music playlist and album tiles, artists and song rows. Numbered album tracks and search results have no separate chooser. It requires previews for that source and a current list. Nothing is applied to another recording just because it has the same name. If you move a file or change a list, you may need to choose again.

**Keep your picture after a restart.** In Remote 22 an Apple Music list can lose or regain its row numbers. Your picture can follow the same ordered list, including songs inside a playlist. If the order conflicts with an earlier visit, Remote leaves the tile blank. A new image from the player still takes priority.

**Fill an album of blank songs.** When choosing a picture for a Music folder, you can turn on **Also use for songs without a cover in this folder**. It starts off. Only playable songs directly inside that folder can inherit the picture. Songs with their own covers keep them. Hold an inherited cover to pick a different one for just that song. Hold the folder again to turn sharing off or remove your picture. Subfolders, Queue and Player stay separate.

### Sync all artwork on this phone

With phone build 31 or later, connect to the player and open **Library → Apple Music**. Open **Playlists** if needed. With previews already enabled and no search in progress, tap **Sync all artwork** above the search box, then **Sync**. On wide screens the button sits beside Search. Each phone keeps its own pictures. An install, restart or Bluetooth reconnection does not start the sync.

Keep Remote open and the player nearby. The phone stays awake during the pass. Large libraries can take hours. This can wake the DX340, open Apple Music and scroll **Downloaded**. It uses Bluetooth, checks playlist covers and song lists, then eligible playlist contents, albums and artists. It can use the filter inside **Downloaded → Songs** for an exact match. It never selects a song, changes volume or searches the online catalog.

From build 32, Remote waits 20 seconds for a slow page during a confirmed sync. On build 33, if the requested page is still arriving, Remote can wait up to 45 seconds in total. If the list changes or a page times out, check the pause message, then tap **Resume** and confirm. Remote keeps the pictures it saved. After a restart it may start the unfinished list at page one, so the checked count can drop. You can still tap **Stop** during the longer wait.

**Stage** on build 33 tells you which part of your library is in progress. Songs and songs inside playlists often take longer than other stages. **Stop** remains available while the page changes. If you see **Progress couldn’t be saved**, keep the app open. A restart may return you to an older page.

**Checked** counts rows. The same recording in different lists can count more than once. **Missing** counts those rows still without a usable image when checked. The count can fall when Remote scrolls back past the mini-player or opens a playlist for its larger picture. A hidden, changed or ambiguous picture can remain missing. **Setup → Library covers** counts distinct saved images instead. Remote 33 can recover clipped images in longer playlists when the first page has row numbers and every later page overlaps unambiguously, up to 2,048 rows.

On build 34 or later, start a full scan to reuse pictures from **Songs** inside playlists. Remote checks the title, artist and player’s full row identity. A matching title alone is insufficient. Different editions, duplicate credits and rows the player couldn’t identify may stay blank. A short last scroll can reveal pictures on rows Remote already counted. Remote saves those pictures without counting the rows again. Builds 34 through 36 keep those matches in memory. After a restart, choose **Start over** to rebuild matches from those versions. Saved pictures stay on the phone.

From build 37, a full **Songs** pass can also save verified matches for an interrupted playlist scan. After restarting Remote, confirm **Resume** on the same phone and player. Remote checks the playlist order, Apple Music session and the saved pictures again before using a match. If a check fails, a row can remain blank. A duplicate song needs distinct neighbours on a matching playlist page. The temporary list contains hashes and a layout flag. It has no titles or player controls and cannot start a scan. Each phone keeps at most one such list. **Clear covers** removes it along with saved pictures and progress.

**A pictured playlist can still have blank songs.** When a song appears more than once, Remote may need to see the rest of the playlist to tell the recordings apart. After reaching the end, scroll back to the blank rows. A saved image may appear then. If **List changed** appears, Remote could not confirm the next rows. Reopen that playlist from **Playlists**. You can keep your saved pictures.

**Gaps inside a playlist?** On build 35 or later, choose **Start over** for a full scan if your last one began partway through Playlists. Apple Music may label the same track differently in Songs and Playlists. Remote can reuse a picture if the title and artist match exactly once in each list and the player identifies both row layouts. A track without a usable picture can stay blank while later rows still save theirs. The playlist cover and the pictures for individual tracks are saved separately.

Tap **Stop** to pause. A page already requested may finish. Leaving the app or switching tabs pauses the sync too. Return to **Library** and choose **Resume** to continue on the same player, or **Start over** to check a changed list. Both keep saved pictures. Remote may need to check an unfinished list again, especially after a restart. If you stop during a local song search, use **All songs** to clear the filter. Clearing saved covers also clears artwork progress.

On build 34 or later, if the same playlist keeps blocking the scan, choose **Skip playlist** and check its number. Tap **Skip and continue** to leave that playlist unfinished. Remote keeps its saved pictures and checks the playlist order before moving on. The skipped list’s unfinished rows leave the totals. The skipped count stays visible. If the order changed, choose **Resume → Start over**. You can also use **Start over** later to revisit skipped playlists.

**Retry a playlist once** is an optional switch in the full scan confirmation on builds with the [playlist retry update](test-results/2026-12-31-playlist-retry.md). Turn it on before **Sync**, **Resume** or **Start over** to keep a difficult playlist from blocking the others. If Remote cannot match a final page or the earlier rows on the way back, it checks the complete playlist order and tries that playlist from the beginning. If a second check also fails and the order still matches, it records the playlist number and continues. Partial rows leave the totals. Pictures already saved stay on the phone.

Use **Deferred playlists** in the paused or finished report to review those numbers. They refer to playlist order at the time of the scan. Opening the report makes no request to the player. The report remains available after a restart if saved successfully, until a new full scan replaces it or you clear covers. Manually skipped and unavailable playlists count toward the overall skipped total separately. **Stop**, leaving Library, a timeout, a lost connection or a changed order still pauses the scan. Each confirmation starts with retries off.

### Recheck one Apple Music playlist

In Remote 38 or later, open **Library → Apple Music → Playlists** and choose a playlist. Tap **Sync playlist artwork → Sync playlist** below its play controls. This can wake the player and scroll Apple Music. Both devices can stay offline. Keep Remote open and the player nearby. The check reads that playlist’s song covers without playing music. **Stop** ends the check after the current request. A new visit requires confirmation.

A paused **Sync all artwork** retains its place and previous counts. The single-playlist result reports that visit separately. Select **Resume** only to continue the full scan. The full scan rechecks its unfinished playlist and updates its own counts.

If the button is missing, open the folder from the beginning of **Playlists**. Previews and player wake access must already be available, and the player must identify the folder. If its order or identity changes during a read, reopen the list. A blank may remain when the player supplies no usable picture or two versions cannot be told apart. Repeated adjacent songs can share a saved image only when the player shows the same image for both together. A verified picture does not grant playback or lyric access.

### Save or repair a smaller selection

**For the full Apple Music library**, the steps below can open Apple Music on the player. Skip them if you want its display to stay off. A queue count covers only the current list. It does not measure the whole library.

1. **On Bluetooth**, open **Library → Apple Music** on the phone. Browse Playlists, Artists, Albums or Songs. Remote saves the small previews it receives. Both devices can stay offline when Apple Music already has the pictures.
2. **To save more without scrolling**, tap **Save covers** in the top bar of an open Apple Music section. On a small screen, use the download icon. This action appears when previews are enabled and the section has more pages. Remote reads up to four more pages of that section, including a page already loading. Stay in Library. Tap **Stop** to finish after the current read. The app does not open each album, download songs or start playback. Several items can share a picture. The number shown at the end is the total on this phone.
3. **For a few blank tiles**, tap **Find missing covers → Find covers**. This short check has a 90-second budget. In **Playlists**, each folder may require scrolling from the top again, so the limit drops from four to two to one as you browse deeper. In **Songs** or inside a playlist it checks up to four eligible titles in Downloads. The number shown counts candidates for this attempt. For a full pass, use **Sync all artwork** instead. Both checks work offline, can wake the player and leave playback alone.
4. **Check the count** in **Setup → Library covers**. The number counts distinct saved previews on this phone across players. Two sizes of the same cover can count separately. Temporary previews are excluded. If a save failed, free some space and browse that page again. The phone can save a matching preview it still has in memory. **Cover options → Clear saved covers → Clear** removes library previews for all players on this phone. Music stays on the player. To stop receiving new Apple Music previews, turn off previews in Companion.

**Checking earlier rows in Remote 30.** At the end of a fully numbered **Songs**, **Playlists** or individual playlist, look for **Look back** (the history icon on smaller screens). Choose **Check covers** to revisit up to four earlier pages. This can expose pictures that the player controls hid on the way down. Tap **Stop** to end the check. Each further batch requires another tap and confirmation. A short list, an incomplete list or a list without reliable row numbers may have no earlier pages available.

**Finding one song in Remote 30.** In the full **Songs** list, press and hold a missing picture. If **Search downloads** appears, select it to look up that title on the player. Return with **All songs**. Remote can save the picture for the original row when the result is an exact match. Repeated titles or incomplete credits may prevent a match. These checks use existing Bluetooth browsing, work without internet and can wake the player. They do not start playback.

**Still missing one picture?** Open the album or playlist and return to the list to reuse its larger image. In **Songs**, tap the picture search icon beside the search field to fill in a suggested title, or enter your own. Tap **Search downloads**, then **All songs**. A search can reveal pictures hidden behind the player's controls. Remote can use a verified match to fill the original row, including [two previously blank pictures on the Pixel](test-results/2026-12-25-offline-fix.md). Searching the player works offline and can wake it.

If a title is ambiguous, a picture is hidden or Apple Music has no image offline, you may still see a music note. If the list changed, reopen **Playlists** or **Songs** to refresh it. Remote never downloads artwork from the web.

When you are out, browse the same player over Bluetooth. Remote reuses a saved preview when it can identify the same item. From Remote 15, if Apple Music omits row numbers, Remote can restore pictures on the opening page and as you scroll. The order and overlap of the pages must still identify the same rows. A changed or ambiguous page may show placeholders until Apple Music supplies the pictures again. On the first visit after an update, the player may send some pictures again. On later visits the phone tells the player which pictures it already has for that page. The list and playback commands still come from the player. From build 34, each phone can keep up to 8,192 distinct previews within 16 MiB of compressed image data. It can link these to 32,768 list entries across Music, Queue and the Apple Music library. If storage fills, an earlier picture can be replaced even if its row was already checked. A saved preview helps only if the player has shown the image at least once and Remote can verify the row. Up to 128 personal covers are stored separately. These survive an app restart. Clearing app data or uninstalling removes them. After you select a song in an album, Remote can show its saved cover while it waits for the matching track picture. It keeps up to 100 track pictures separately. **Setup → Library covers → Cover options → Clear saved covers** removes saved previews and personal covers. The separate Player picture cache stays intact.

With previews enabled, a blank row in Songs or a playlist can show the current song’s picture after you tap it. Remote waits for the player to confirm the song. This picture can disappear when you play something else.

**Keep a missing cover.** From Remote 23, press and hold the temporary picture in the song list. Choose **Keep cover** to save a small copy on this phone. This also works in **Queue** for Mango Player and Apple Music when Remote can confirm the current row. For a blank queue picture, press and hold it to choose a local image. Wait until the page finishes loading. If the song already has its own preview or the row cannot be identified safely, Remote leaves that picture alone. A changed queue can need a new match.

**Save a Player picture for offline use.** On Remote 24 or later, open the picture in **Player** and choose **Keep cover**, or press and hold it. Confirm the recording. If it has no picture, tap the blank sleeve and choose your own local image. Remote saves a small preview on the phone. It appears on **Player** and **Lyrics** if that exact recording returns without artwork. Images from the player still take priority. To remove your copy, enlarge the picture and choose **Manage cover → Remove cover**.

These choices work separately for Mango Player and Apple Music. Wait for the current track, album and length to arrive. The player must allow pictures for that source. A queue preview alone cannot be kept from Player. Manage that row in Queue. A Player choice does not fill the queue or library.

Scroll to see more. Supported lists load the next rows automatically. After saving covers, tap the item you want once. **Finding your selection…** means the phone is checking the current row on the player. After loading several more pages, finding an earlier song can take 15 seconds or longer. If the library has changed, reopen the section and choose the item again. You can tap another section once while more tracks load. If you see **Opening Albums…**, Remote is finishing the current read before it switches. If you leave Library or lose the connection, the switch is canceled.

When filtering loaded rows, clear the field to continue scrolling. In an album or playlist tap a track. On a playlist with both controls, use **Play from start** or **Shuffle**. **Play first song** selects a single row where available. Keep Apple Music downloads managed by Apple Music on **SD Card**.

**Artwork.** Tap the cover in **Player** to enlarge it. Pinch to zoom. It uses the picture already on your phone, so small previews may look soft. A music note appears when there is no image.

**Long messages.** If the status on Player ends in an ellipsis with an information icon, tap the message to read it in full. You can swipe over the message to scroll to Lyrics or the volume controls, including in landscape with larger text.

### Read lyrics on the phone

**Only three lines that stay still?** A one-time Apple Music excerpt has no timing. Choose **Check offline lyrics** if you have a saved copy, **Find in Music** for a matching local file, or **Add timed LRC** when offered. The player can stay asleep while Remote checks saved lyrics. A timed file for the same recording lets Remote follow the song. On build 35 or later, if a timed line and its translation together are taller than the reader, Remote shows them in overlapping sections during that line. Drag to read at your own pace and tap **Follow** to return to the current line.

**Missing lyrics on the current song?** In Remote 24, check the album and exact length in **Lyrics**. If you have a collection file, choose **Import lyric collection** or **Add to collection** there. Remote checks for the current recording again on this phone after you save. To prepare files without copies of the music, [use an LRC folder](offline-lyric-collection.md#prepare-lyrics-without-a-matching-audio-file).

**Only part of the song appears?** From Remote 25, if you have already imported a collection, open **Lyrics → … → Compare phone lyrics** on a Music file or saved copy. Check the line counts and last cue. Tap **Preview phone lyrics**, then **Original** to go back or **Save** to keep the preview for this recording. [Compare two copies of one song](offline-lyric-collection.md#compare-two-copies-of-one-song).

**Many local LRC files?** From Remote 17, [prepare one offline lyric collection](offline-lyric-collection.md). Select the player and music app, then open **Setup → Offline lyrics → Lyric collection**. The phone checks the file and asks before saving it. You can do this separately for Mango Player and Apple Music. From Remote 18, if an artist credit differs, tap **Search offline collection → Search by title only**. This works on new imports. Confirm the recording and timing before saving a different version.

From phone build 7, **Setup → Connection help** shows the installed release. A local file can open before the first playback time arrives. Timing starts when the player supplies a usable position. The same file stays open. Sharing a version with the Watch still requires a matching recording clock.

With **Lyrics** open, a song change clears the old lines and checks for the next recording. If a second remote asks for the same local file at the same time, the updated Companion can check Music once for both. From phone build 13 a large file can take up to 45 seconds if it is still arriving. You can leave Lyrics open. A track change discards the previous result. **Lyrics check timed out** means the check did not finish. Tap **Try again** to repeat a Music lookup with the player asleep. If no matching file exists, add your own LRC or TXT below. Only timed lyrics can follow playback.

On phone build 19, **Checking current song…** can appear just as the timer runs out. The reader hides the last song’s title, picture and words while it waits for the player. Leave it open. After a brief delay it can ask for the current song once over Bluetooth. If the player is still catching up after eight seconds, **Refresh player** is available. This check keeps Apple Music’s screen closed. Pausing or receiving a corrected time for the same song can bring its words back.

For Mango, the elapsed time comes from the player when its timer is visible. **Last seen on Mango** marks a frozen reading. A dash means there is no current timer to show. Timed lines can still move using the playback estimate. Pausing can show a reported position while the screen is off.

For an offline example, open [Glass Harbor](../phone/test_support/Glass-Harbor.lrc) and save the raw UTF-8 file on your phone. With a named track on Player, choose **Lyrics → Add lyrics → Open LRC or TXT file**. At 0:30 the example highlights **Paper boats** with **紙船** underneath. Its last cue is a rest at 1:20. The sample contains original test lines and no audio. Close it without saving to keep it separate from that recording.

The [25-second word timing example](../phone/test_support/Glass-Harbor-words.lrc) uses the same bilingual text with faster test cues. At 0:10 it highlights **Paper**, then **boats** at 0:11.5. Use the reader to preview the file without saving it to a real song.

**Updating your files.** From Remote 23, use **Lyric collection → Add or update** to add just the new songs or replace changed files too. [Review what gets kept](offline-lyric-collection.md#add-songs-or-improve-the-timing-later).

**Choose which copy to read.** If your phone collection has more complete lyrics, use **Setup → Offline lyrics → Lyric collection → Use phone first** in Remote 21. Exact matches by title, artist, album and duration open without requesting the player file. **Use player first** restores the default. Each player and source remembers its own setting. An individual save still takes priority.

**Automatic collection matches** normally come after individual saves and matching files on the player. Look for **Offline collection** in Lyrics. If the title and artist match a different album or duration, **Other recordings on this phone** lists possible versions. Tap one to preview it. If the names differ, tap **Search offline collection** or **Change title or artist** and enter the spelling on your file. Save a version only after checking the timing. A preview never moves playback.

**Away from Wi-Fi and mobile data** you can use **Player → Lyrics** on a playing or paused Mango or Apple Music song. In Library or Queue you can also tap the lyrics icon beside the current song if there is room. It always follows the current song. Opening Lyrics never starts playback.

1. Remote checks for a saved copy on this phone. Tap **Save offline** (or **Save** on a small screen) for each recording you want to keep. The next visit can skip the Bluetooth lyric read.
2. With **Internal storage → Music** already shared, Companion can read a matching `.lrc` in UTF-8 or UTF-16 with a byte order mark over Bluetooth with the player display off. Put it beside the FLAC or WAV with the same name, such as `01. Sample.lrc` and `01. Sample.flac`. Keep the file and its UTF-8 text within 40 KiB and 600 lines. In Music a lyrics icon means Companion saw a matching filename. The contents are checked when you open Lyrics.
3. For an untagged WAV, choose it in **Music folders**. If Mango confirms that exact file and title, Remote 15 can read its matching lyrics even without an artist tag. Without that confirmation the song may need more details. Both players can also match a unique artist, album and song. For Apple Music you can put a timed file in **Internal storage → Music → Artist → Album → Song title.lrc** without copying any audio. Use the exact title shown on Player, including any version in parentheses. If a matching FLAC or WAV is there, use its filename as in step 2. This leaves Apple Music's SD Card downloads alone.
4. **Different concert or album name?** For both sources, Companion can check the local recording’s title, artist, album and length when folder names differ. It skips conflicting lyric headers or an ambiguous concert version. An Apple Music download by itself may have no shareable lyrics. If it cannot identify a single recording, tap **Find in Music** in the reader or **Lyrics options**. Compare the current album with the album, disc and filename in the list. Choosing lyrics leaves playback unchanged. **Reload list** retries an expired or incomplete search. A large or deeply nested collection can exceed the search limits.
5. **No files listed?** If the search stopped early, some folders are still unchecked. Use **Reload list**, or choose **Add from phone** for a file you already have. On build 8 you can leave **Find in Music** open. At the next song the list closes and Lyrics checks that song’s saved copy and shared Music files automatically. Finish adding or editing a file before changing songs.
6. **Keep a version you chose.** On both Android and iPhone from build 32, choosing a file in **Find in Music** saves the first offline copy automatically when the recording has a known player, source, title, artist, album and length of at least one second. Check for **Offline** in the reader. If a copy already exists, another choice is a preview until you choose **Replace offline copy**. If the reader does not show **Offline**, use **Save offline** when available. The player files stay unchanged.

**If Bluetooth cuts out while you’re reading**, leave Lyrics open. From phone build 9 the old words disappear and **Reconnecting to player…** can appear. For up to 30 seconds the reader waits for automatic reconnection and a fresh song check from the same saved player. It then checks the phone copy and shared Music folder again. If the song changed, it checks the new recording. The previous choice, screen read and playback commands are never repeated.

If you leave during a file transfer or song change, return to the app. On the same saved connection, Remote checks the current song and opens its saved or matching file. It does not search while hidden. From **build 12**, if a dialog covers Lyrics, dismiss it to resume the check. **Waiting for song details** means the player has yet to confirm the recording. Leave Lyrics open. You do not need to tap again.

If the phone closed Remote completely, open the app again. Wait for your saved player to reconnect, then open **Lyrics** once. Your saved version stays on the phone. When the next song starts, leave the reader open. The old words should disappear and the new song’s offline copy should load automatically.

If you stopped the connection, changed players, were editing or saw an approval prompt, check the title before reopening Lyrics. **No offline lyrics yet** means the check finished without a matching copy. Look under **Find in Music** or **Add from phone**. Reconnecting cannot supply missing words.

On a miss, Remote 14 shows where to put a file when the name is safe to use. For Mango, keep the full track filename including its number and replace only the extension with `.lrc`. For Apple Music, if there is no matching local recording, follow the exact `Music/Artist/Album/Title.lrc` suggestion in the shared Music folder. Leave Apple Music’s download folders alone. Use a timed file for the same recording. Plain text stays readable without moving the highlight. **Add from phone** keeps a separate copy for that phone.

With the updated Remote, opening **Lyrics** checks offline copies and keeps the player asleep even on a miss. To read the Apple Music screen instead, choose **Read Apple Music lyrics** on the empty screen or in **Lyrics options** when available. This separate action can wake the player. If you see only three lines, those are the words Apple Music shared at that moment. They have no timestamps, so the highlight cannot advance. The reader never opens the player screen repeatedly to collect more lines.

From build 32, tap **Find in Music** below the excerpt to choose a timed file, or use **Add timed LRC** when no player file picker is available. **Check offline lyrics** checks this recording again without opening the Apple Music screen. The saved timed file can follow the song on the next visit. Set this up separately on each phone before heading out.

**Apple Music in iPhone build 26.** Open **Player → Lyrics**. With a matching timed file the highlight follows each timestamp. The reader keeps a supplied second line. Where a translation is missing it tries to add **繁體中文** under the original using the phone's installed languages. Simplified Chinese can be converted on the phone. Other languages need a supported pair already downloaded in Apple Translate on iOS 26 or later. An unavailable pair leaves the original words readable. These translations stay in the open reader and leave your files unchanged.

**No timing** means the words from Apple Music have no line timestamps. If the offline check found no file, **Read Apple Music lyrics** can request a one-time excerpt from the player. The app never reopens that screen for a new song on its own. For automatic line following, use a timed file for the same recording.

**Visible lines on the player** means you’re seeing what Apple Music exposed on the DX340 at that moment. Some songs highlight whole lines and others highlight individual words. Companion reads either layout and keeps each visible translation directly below its line. The [offline DX340 check](test-results/2026-12-24-physical-offline-media.md#apple-music-vocals-with-the-player-offline) returned five or seven lines on two vocal tracks. It woke the player even from Home. An instrumental can have an empty panel. Near the end of a song you may see only the last line or no words. Tap **Refresh** for a fresh view. This does not seek, scroll the player or start playback.

Reading the panel offline [worked on three songs on the Pixel](test-results/2026-12-25-pixel-offline-apple.md#visible-lyrics) and woke the DX340 each time. Apple Music panel text stays in the open view. Remote discards it on close, background, disconnect or song change. After returning to the app, check the title and tap **Open lyrics again** or **Open current lyrics** if prompted. Returning alone does not read the panel again.

**Mango time on Android, iPhone and Watch.** While Mango’s full player is visible on the unlocked DX340, its existing Companion accessibility option can send the displayed second to Remote. **Last** or **last seen on Mango** means that reading is at least three seconds old. **≈** or **Estimated timing** means Remote has a playback estimate for this recording, for example after resuming while the screen is off. A direct reading takes priority. A dash means neither is available. When paused, Remote shows the stationary position. Bring Mango back into view to resume live readings. This check never wakes the DX340. Timed lyrics can keep moving while the screen is off, using the playback clock. Adjusting the lyrics leaves the displayed time unchanged.

**Following another song on Android and iPhone.** Leave **Player → Lyrics** open. When the song changes, Remote clears the previous lines, waits for the new track details, then checks the saved recording and shared Music automatically. If a file or the song details are missing, leave the reader open for the next song. A search, version picker or edit in progress never carries over. You still choose whether to read Apple Music’s screen or search online. After a disconnect or leaving the app, check the title and reopen the reader if prompted. See [what was tested on the Pixel and what remains on iPhone and Watch](test-results/2026-12-26-windows-mango.md).

**When the DX340 has words but Remote does not**, check the source. For Mango, Companion looks for a matching LRC beside the recording in the shared folder. If a concert folder name differs from the album tag, Companion checks the recording tags and duration. Another version with the same title and a different length can be ruled out, even if that version is an M4A. An unknown duration, a second possible match or a conflicting lyric header can prevent automatic display. Use **Find in Music** to choose the right version. For Apple Music, a visible excerpt on the player does not mean a complete file exists in Music.

* **Have the words already?** Choose **Add lyrics**. Paste text or open an `.lrc` or `.txt` file in UTF-8 or UTF-16 with a byte order mark up to 64 KB and 600 lines. Plain text scrolls by hand. LRC timestamps follow the player position. Give two lines the same timestamp to show them together, for example `[00:12.50]Morning` and `[00:12.50]早晨` on separate lines.
* **If Files rejects a selection**, choose another file from the same screen or paste the words. A different set of lyrics opens as a preview. Use **Review → Replace offline copy** only to change a saved version. If you leave Remote again while a file is loading, tap **Open lyrics again** if prompted and check that the right recording is showing. If the reader shows **Waiting for timing**, give the player time to report its position after returning from Files.
* **Need a recording?** Choose **Find online**. Check or edit the title and artist before pressing **Search LRCLIB**. Only this search needs internet on the phone. The request sends those fields to [LRCLIB](https://lrclib.net/docs), an independent service. It receives the usual network information such as your IP address. Choose the version with the right artist, album and length. Catalog coverage, timings and translations vary. You can leave the artist blank or shorten a title. Playback still uses Bluetooth.
* **Wrong version?** Tap **Versions** at the bottom of the reader or **Lyrics options → Other versions** to try another result without repeating the search. Choose **Edit search** to return to the title and artist. Editing alone sends nothing. Tap **Search LRCLIB** when you are ready. The list clears when you edit the fields, leave the reader, put Remote in the background, disconnect or change songs. Selecting a version leaves any saved copy in place until you replace it.
* **Read along.** With timed lyrics open, **Synced** means the reader is following playback. For Mango, this also requires a recent reading from its screen. **Timed** means the words have timestamps. When Mango sleeps, the last observed time stays labelled **Last**. Without a direct reading you may see **≈**. The words can keep advancing from the playback clock. When paused, the reader stays at the reported position. **Waiting for timing** means Remote needs a fresh position. Enhanced LRC with word timestamps such as `[00:12.00]Good <00:12.75>morning` also highlights the current word. Plain text and Apple Music’s visible excerpt scroll by hand.
* **Move through the song.** Scroll to read ahead. Tap **Follow** to return immediately, or leave the screen alone for six seconds during playback. If the source supports seeking, tap a timed line and confirm the time to jump there. The highlight updates from the player’s reported position. A paused song stays paused.
* **Adjust the display.** Open **Lyrics options** to adjust text size, show or hide the second line or shift the timing by 0.25 seconds per tap. On iOS 26 or later, supported language pairs installed in Apple Translate can translate phone lyrics into English or Traditional Chinese. Generated translations stay in this view.
* **For later.** Tap **Save** (the **Save offline** action) after adding your own text or choosing a result. This saves your chosen lyrics and timing preference privately on the phone. Matching requires a known player, source, title, artist, album field and duration. An incomplete or changed recording identity can make a saved copy unavailable. Remove a song with **Lyrics options → Remove offline copy**. **Setup → Manage saved lyrics** handles up to 200 individual saves. Remove an imported collection separately using **Lyric collection** on the same player and source. Music files and Apple Music downloads stay on the player.
* **On iPhone.** With timed phone lyrics open, tap **Live Lyrics → Show on Lock Screen**. The same action is called **Lock Screen & Dynamic Island** in Lyrics options. Anyone who can see that display may see the words. Allow Live Activities on the phone. The player sends timing only while playing. iOS may delay updates when the phone sleeps. If the activity goes stale, reopen Remote. To end it, use **Stop Live Lyrics** or dismiss the activity. It applies to this song only, for up to one hour. Dynamic Island requires a compatible iPhone. See [personal installation](iphone-without-app-store.md).

* **Apple Watch build 5 or later.** Open **Lyrics** on the Watch for a matching file in shared Music. To use your own iPhone copy, leave that reader open and tap **Lyrics options → Send to Apple Watch** on the phone for the same track. The updated phone shows the reply under Send. On build 6 the Watch also offers a timer button to bring late lyrics forward. See [requirements and test status](apple-watch.md#read-lyrics-on-watch-build-5-and-later).

### When playback changes

Tap the song once. A progress indicator marks your choice while the player responds. During that time, tapping another row does nothing. To change songs, wait for the indicator to clear and tap the song you want. If Library reports that a source is unavailable, tap **Back to Player** to use its available controls.

**When changing folders in Music**, allow Mango time to reach the file. On the [tested DX340](test-results/2026-12-19-apple-library.md#twenty-local-music-files-on-118-and-65), the first song after changing artists took about 11 seconds to appear as playing. You can leave the player in your bag with phone wake enabled. Wait for the title and Pause button before making another choice.

**After changing headphones**, allow a moment for the output to settle. Check the volume number for the new output. The DX340 can remember a different number for each route. Open **Player** on your phone. If playback has continued, leave it playing. If paused, tap **Play** once. When Mango stops and resets the position, tap **Restart** once to start that track from the beginning. It can take about three seconds to confirm. In [the DX340 tests](test-results/2026-12-17-bluetooth-output.md), this worked with the screen off and without Refresh.

**To open Apple Music after changing headphones**, check the output level, then tap **Playlists** from Player. Choose a playlist or switch to **Albums** or **Songs**. You can start there even if the previous song is paused. [On the tested DX340](test-results/2026-12-21-output-recovery.md#127--78), Remote returned from Home with the right track and opened Albums without Refresh. The library may light the player's screen.

**To hear a different song in Mango**, tap **Play previous** or **Play next** beside the center button. These start the neighboring track even if the current one is paused or stopped. You can leave the player in your bag. An unavailable direction is dimmed, for example at the beginning or end of the queue. If the queue changed, check the title before choosing again. While music is playing, the usual skip controls follow Mango’s own behavior. The checked choices require a supported Mango version and an identifiable queue. Use **Music folders** to pick a file directly.

If the output changes mid-tap, Remote can cancel the selection. A source may already have received it. Check the current song, playback state and volume before tapping again. Pause stays available when the player supports it. Reconnecting never repeats a play command.

### Control the player volume

Open **Player** in DAP Remote. The number beside **Volume** is the level reported by your player. The scale depends on the player and its current output. The number alone cannot tell you how loud the headphones will sound. With both apps updated, no setup is needed.

* **Drag the slider thumb** to preview a level. Release to change the player once. Tapping elsewhere on the track leaves it alone.
* **Tap − or +** for one step. Wait for the player to return the new level. For an increase of more than five steps, check the output, current level and number of steps before confirming. Tap **Cancel** to leave the level alone.
* **Use the wheel** whenever you prefer. Connecting or reconnecting does not set a level.
* **Stay in Library or Queue.** Tap the speaker beside Play to see the output and adjust the player. Tap **Close volume** to return to your songs. If the connection or output changes, check the new level before adjusting again. On a very small screen or with optional limits, use **Player** if you don’t see the speaker.
* **Use the controls in Remote.** The phone’s physical volume buttons still control the phone.
* **Keep reading lyrics** by tapping the speaker at the top of the reader. It shows the same slider when the current player supports it and there is room. Tap **Hide volume** to return to the lyrics controls.
* **Checking volume…** keeps the controls unavailable while Remote waits for a fresh reading. If you see **Last volume**, tap the refresh icon beside the number. This requests the current level without changing it.

The slider works with a local playing or paused session. If you see **Read only**, open the selected music app on the DX340, pause other music apps, and check that the output is adjustable. If the wheel, connection or output changes during a drag or confirmation, Remote drops the pending change. If the player already received it, check the returned level before trying again. Check the level again after changing headphones, amplifier or gain.

**Optional limits** are available in **Companion → More options → Phone volume → Optional volume limits and sources**. With one song playing, choose the maximum with the wheel and tap **Use … as maximum**. Turn down to the minimum, listen to both levels and tap **Enable phone control**. This changes the phone to step buttons inside that range. To return to the slider, choose **Use normal volume · clear all limits**. These temporary limits clear if Android detects an output change or Companion restarts. Older versions may require a local range before showing volume controls.

### If playback or browsing stops

If a song request was interrupted, check Player before trying again. Remote can refresh the state or reconnect to a saved player. It leaves any retry of a song or volume change to you. You can save a report under **Setup → Connection help** without reconnecting or starting a song.

**Player connected** with no music controls means the selected music app is unavailable. Choose an available app below the message. If the list is empty, enable Mango Player or Apple Music on the player and tap **Refresh player**. Bluetooth pairing can stay in place.

If Mango shows a title but stops, its music index may point to an old file. When offered, use **Open local folders** and select the actual file once. If a page expires, browse again. A second track with the same title can be a different queue entry. Check Player first if you see a selection warning.

If Mango folders say **browsing isn’t running**, open **Companion → More options → Manage browsing → Open Accessibility settings** on the player. If **DAP Mango browsing** (**DX340 Mango browsing** on earlier builds) is already on but stays inactive, turn just that service off and on again. Tap **Browse source library** once on the phone. You can keep using the supported playback controls and native albums without this step.

**Find a song without waking the player.** On Remote 78, open **Queue** and tap the magnifying glass. Search by title. A result keeps its original number, which helps if two recordings have the same name. Your search text stays on the phone. If there are more titles to check, scroll toward the end or tap **Search further in queue**. Tap the song once to play it. To leave search, tap **Cancel** on iPhone or the top-right × on Android.

Search covers the current queue. For a song outside it, open **Music folders** or the Apple Music library. If Apple Music updates the order, Remote closes the old search so you can see the new list. The circular arrow beside Search refreshes a loaded queue.

**Pick another song in the current Mango queue.** On supported builds, open **Queue** and tap a numbered song. The number distinguishes recordings with the same title. A play or pause marker shows the current song when Mango confirms the exact row. You can leave the DX340 display off. To change albums or select a file by name, use **Player → Music folders**.

**Choose another Apple Music song without waking the player.** Open **Queue** to see the current song and upcoming tracks. On supported versions, tap a numbered song. Apple Music may remove earlier tracks, so the numbers can change. Leave Queue open to see the new order. The marker beside the current song shows whether it is playing or paused.

If the list still says **Queue changed**, tap **Refresh queue**, then select the song again. Remote never repeats the old selection. If Queue says **Read-only queue**, choose tracks from **Library**. Rows without enough information to identify the song stay disabled.

If Remote reports an Apple Music region notice, check the notice on the player and handle it there. Then use the reload icon in Library. The app never accepts a music-service prompt on your behalf.

Mango can keep an old SD-folder listing. A fresh SD-root browse may briefly switch the player through Internal Storage and back to reload it. If an old folder was removed, browse again after the error. Remote leaves that choice to you.

If **SD Card** is unavailable, check the card on your player and browse again after it is mounted. Internal Storage stays separate. You may need to clear a stale SD screen on the player.

## If connection needs attention

| What Remote shows | What to do |
| --- | --- |
| Bluetooth is off | On Android, tap **Turn on Bluetooth** and allow the system prompt. On iPhone, turn on Bluetooth in Settings and return. If you disconnected intentionally, tap Connect. |
| Allow Bluetooth access | Allow Nearby Devices/Bluetooth access. If Android no longer asks, use Open app settings → Permissions → Nearby devices → Allow, then return and Connect. |
| Set owner PIN | Connect one already certified Android phone. On the player start PIN setup, then allow it under Setup → Privacy on the phone. Set the PIN twice on the player. |
| Verify this app | Confirm that you started direct approval on the player. If verification is unavailable, use computer certificate setup. |
| Trust a computer | Import the public authority file on the player. Type the computer ID shown by [the offline signing tool](offline-installation-certificates.md). |
| Certify this installation | Save the request from Companion, sign it with the ID shown by Remote and import the installation certificate. Choose **Reopen phone setup** on the player and **Reconnect for approval** on the phone. |
| Approve this phone on your player | Enter the eight digits shown by Remote under **Phone request** in Companion, then tap **Approve** before setup closes. |
| Another controller is connected | Older Companion builds require a handoff. Choose **Take control on this phone** on the current tab to switch. Your music stays on the player. Cancel leaves the other controller in charge. |
| Switching control | Wait for the player to confirm. If control changed in the meantime, tap **Connect** to check again. Remote never repeats the switch automatically. |
| The offer to switch ended | Tap **Connect** on the phone to check who has control. If needed, choose **Take control on this phone** again. |
| Control moved to another device | Tap **Connect** when you want to control the player again. Confirm a switch only if needed. |
| Connection needs another try / timed out | Make sure Companion has phone control enabled and the player is nearby, then Connect again. For an already approved phone, another pairing window is normally unnecessary. |
| Your saved player is unavailable | Use Setup → Choose another player only when you intend to change players. Remote does not silently substitute another player. |
| A library page is stale | Browse again or refresh Queue before selecting. Repeatedly tapping an old song does not recover a stale page. |

The [December tests](test-results/2026-12-16-connection-recovery.md) cover both startup orders, the player window closing, returning after more than 30 minutes with Remote stopped, a short interruption during playback, a late return after about two minutes without Bluetooth and Android restarting the service after ordinary process loss. Recents removal, a force-stop, reboot and device power-off are different cases. Remote cannot turn on a powered-off player.

This guide describes the shared interface. See [status](status.md) for the DX340, Pixel 9a and personally signed iPhone builds tested so far. The [Pixel offline checks](test-results/2026-12-25-pixel-offline-apple.md) cover temporary Apple Music excerpts and saved library previews. See the [follow-up tests](test-results/2026-12-25-offline-fix.md) for missing pictures, timed files and display sleep. Other players need separate verification. Native reference apps and older APKs may have different labels. Keep existing approvals and system bonds when reconnecting.
