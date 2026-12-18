# CampingSet

Camp out with your friends: a tent to sleep in and a s'mores table to make a snack at the campfire.

**This mod was coded with AI.**

## How to use it

Press **T** or click the little tent button on the screen (you can drag it where you like) to open the camp menu.

### The tent
- "Pitch a tent" puts a tent in front of you. "Pack up your tent" takes it away again.
- Walk to the door and press **E** to crawl into a sleeping bag. The tent sleeps two, one in each bag.
- Press **E** or **Space** to get up. You step out of the door.
- While you are asleep, little Zzz float over you and the tent glows warm.

### The s'mores table
- "Set up a s'mores table" puts a table in front of you.
- Stand by the **sticks** and press **E** to take a stick. Go to the **marshmallows** and press **E** to put one on the end.
- Hold the stick out over a **campfire** (the one you can place in the game). The marshmallow turns white, then golden, then brown, then black, and then it catches fire. Watch the toast bar at the bottom. The golden zone is the best.
- Take a **graham cracker** and a **chocolate** bar from the table (press **E** at each).
- Go to the **plate** and press **E** to make a s'more. The marshmallow has to be at least a little toasted.
- Press **E** to take a bite. It takes three bites.
- "Put away what I'm holding" in the menu lets you drop everything.

## Good to know
- Everyone who has the mod sees the tents, tables, sleepers and what is in your hand. Players without the mod do not, and they will see a sleeper standing where the tent is.
- You cannot sleep while holding a stick or a s'more.
- The tent and table do not block you from walking through them.
- It works on any server. Nothing has to be changed on the server.

## For modders
Source and tests: https://github.com/faytleingod499/CampingSet (MIT license).

### Building and testing
- Rebuild the pack: `godot --no-window -s pack.gd`, then `./build.sh` makes `out/CampingSet-<version>.zip`.
- Tests: `tests/run.sh` runs the logic checks with the real game's player and campfire scenes. It needs a decompiled copy of the game (set `GAME`) and Godot 3.5.3 (set `GODOT_HEADLESS`). `tests/shot.sh` renders pictures of the props.
