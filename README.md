# CampingSet

Camp out with your friends: a tent to sleep in, a s'mores table to make a snack at the campfire, and a log to sit on.

**This mod was coded with AI.**

## How to use it

Open the props menu like normal. You will find three new props: **Tent Prop**, **S'mores Table Prop** and **Log Prop**. Place them like any other prop. There are no buttons or settings. Each one uses the game's own [E] prompt.

### The tent
- Walk to the door and press **E** to crawl into a sleeping bag. The tent sleeps two, one in each bag.
- Press **E** or **Space** to get up. You step out of the door.
- While you are asleep, little Zzz float over you and the tent glows warm.

### The s'mores table
- Stand by the **sticks** and press **E** to take a stick. Go to the **marshmallows** and press **E** to put one on the end.
- Hold the stick out over a **campfire** (the one you can place in the game). The marshmallow turns white, then golden, then brown, then black, and then it catches fire. Watch the toast bar at the bottom. The golden zone is the best.
- Take a **graham cracker** and a **chocolate** bar from the table (press **E** at each).
- Go to the **plate** and press **E** to make a s'more. The marshmallow has to be at least a little toasted.
- Press **E** to take a bite. It takes three bites.

### The log
- Walk up to the log and press **E** to sit. A log seats two.
- Press **E** or jump to stand up.

## Good to know
- This mod needs **LureRefreshed**. It adds the props to your props menu for free.
- Everyone who has the mod and LureRefreshed sees the props, sleepers and what is in your hand. Players without them do not see the props.
- You cannot sleep while holding a stick or a s'more.
- The props do not block you from walking through them.
- It works on any server. Nothing has to be changed on the server.

## For modders
Source and tests: https://github.com/faytleingod499/CampingSet (MIT license).

### Building and testing
- Rebuild the pack: `godot --no-window -s pack.gd`, then `./build.sh` makes `out/CampingSet-<version>.zip`.
- Tests: `tests/run.sh` runs the logic checks with the real game's player and campfire scenes. It needs a decompiled copy of the game (set `GAME`) and Godot 3.5.3 (set `GODOT_HEADLESS`). `tests/shot.sh` renders pictures of the props.
