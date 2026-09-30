# Mobile feed tutorial videos

Upload the four final MP4 files to `backend/public/uploads/tutorials/` on the
API server using these exact names:

1. `01-find-friend.mp4`
2. `02-chat-background.mp4`
3. `03-app-background.mp4`
4. `04-music-player.mp4`

Upload the four static PNG covers to the same directory using these exact
names:

1. `01-find-friend-cover.png`
2. `02-chat-background-cover.png`
3. `03-app-background-cover.png`
4. `04-music-player-cover.png`

They are served by the existing `/uploads` static route and are displayed only
in the mobile feed. The tutorial cards and covers use a vertical `9:16` aspect
ratio. A static cover is shown until the user presses Play, so the feed does not
look like a frozen application screen and does not initialize every video while
scrolling. Keep each video at or below 30 seconds. H.264 video with AAC audio in
an MP4 container gives the broadest Android compatibility.
