# Trial: the robot in 3D

Does a 3D buddy cost more than today's 2D one? The same robot, window and two-second motion (a wave, a sway, one blink, 30 pictures
a second) shown in four ways. The programs here are not part of the app, and never touch the installed one.

| Case | What it is |
| --- | --- |
| `empty` | the bare window |
| `flat` | today's drawing code, `BuddyArt.Layers` |
| `live` | the 3D model drawn live by SceneKit, only when a pose changes |
| `frames`, `shared` | 61 pictures of the 3D model made earlier; kept as `CGImage`, or in `IOSurface`s |

```
./run.sh build DIR
./run.sh round DIR results.txt 1 && ./run.sh round DIR results.txt 2     # three times
./run.sh table results.txt
```

A small window appears at the bottom left while it measures. `robot.mesh.gz` is the packed model (`pack-model.py`).

## Measured on an M1 Max, 2026-12-26

Middle value (lowest..highest). Program only; CPU is a share of one core, GPU a share of the time.

| Case | Memory at rest | Memory moving | CPU moving | Own GPU time moving |
| --- | --- | --- | --- | --- |
| `flat` | 14 MB | 15 MB | 13.3% (11.9..15.5) | none (WindowServer only) |
| `live` | 23 MB | 29 MB | 5.8% (2.7..7.4) | 1.5% (1.3..1.5) |
| `frames` | 16 MB | 66 MB | 1.6% (1.5..1.7) | none |
| `shared` | 40 MB | 40 MB | 1.3% (1.0..2.0) | none |

Standing still or only breathing, every case stays under 0.3% CPU (middle value) and draws nothing.

- `live` was moving in 5 runs, `flat` and `shared` in 6, `frames` in 2; the resting cases have 1 to 3 quiet runs each. 14 of 55
  runs were left out because the Mac was busy.
- WindowServer and the whole GPU could not be told apart between the cases: the Mac was in use, and the same case moved by more
  than the cases differ (WindowServer +5..+35 points of a core for `live`, -4..+37 for `flat`). The whole GPU was busier with
  `live` (middle +32 points, against +15 for `flat` and +17 for `shared`) at its lowest clock; power differed by about 0.1 W, within
  the noise. Not measured on battery.
- `flat` draws its body again for every picture of a wave, which is where its CPU goes. The pictures' memory grows with their
  number: about 0.43 MB each at 328 x 336 pixels, and `CGImage`s are held twice.
- `SCNView` gave 20 or 60 pictures a second for 30 poses, so `live` draws with `SCNRenderer` into a `CAMetalLayer`.

## The cat in the app

After the trial one character of the app became solid: `BuddyCharacter.cat3d` (`Buddy/Buddy3D.swift`), a choice beside the flat
cat. It is drawn into a picture like the others, so hats, colors, sizes and holiday scenes work unchanged.
`./run.sh try DIR` shows it alone, with its real movement.

Same bench, `cat` and `cat3d`, three runs of 3 seconds moving: 12 MB and 9..14% CPU for the flat cat, 30 MB and 15..17% for the
solid one (own GPU time 1.1..1.5%). Only breathing, one run: 12 and 24 MB, both 0% CPU. With jointed arms and a shadow the first
version took 37 MB and 18..20%; now the limbs share their corners, the coat is painted once, and the meshes and the shadow map
are smaller. Most of the memory left is SceneKit and Metal themselves. After a minute without a new picture the model is let go.

The second solid character, `BuddyCharacter.archi` (`Buddy/BuddyArchi.swift`), beside Cat 3D at 30 pictures a second, three runs:
37 and 31 MB, and about the same CPU (6..15% and 5..16% of a core) and GPU (1.3..1.9% and 1.2..1.6%). Standing still it costs nothing
either. Its hundred-odd small shapes are merged per joint first; without that it took about 5 points of a core more.
`./run.sh try DIR archi` opens it on its own.

## Less for the same picture, 2026-12-28

A profile of Archi's idle acts showed that drawing it in SceneKit was the smaller part. More went into what came after: Core Animation
matched the finished `CGImage` to the display's colours on the processor, CoreGraphics blurred the shadow there, and the picture was
copied on the way. On the screen a solid character now goes straight into an `IOSurface` (`Buddy3D.film`), with the shadow
and the edges done by two small compute kernels. Pictures for the menu are still made the old way (`BuddyArt.picture`); the Buddy suite
compares the two (at 1.5 and 2 pixels a point no channel is more than 5 of 255 apart).

The app's own window and tick loop (`BuddyView`), medium size, pointer still, old and new side by side for 120 s: 2.8% of a core before,
1.4% after (another pair, 40 s: 5.1% and 1.8%). Compare only runs made at the same time: the same picture costs two to three times
more when the Mac's processor runs slowly. The rest of the app, asleep, took 2.3% in the same minutes, mostly its readings every 2 s.
