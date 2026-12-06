# Voice-over for the demo video (4:42)

The edited video (`~/Movies/DeviceMesh-demo.mp4`) is silent. Each line below starts at the time shown; read at a calm
pace, about 150 words a minute. Silence between lines is fine: the screen carries those moments.

**Recording:** record the whole script in one take (`docs/voiceover_tts.txt` has one paragraph per line below);
`python3 tools/video/mix_voice.py <take>` splits it at the paragraph pauses and starts each paragraph at its time.

Every line says only what is on screen at that moment (checked against the cut, frame by frame).

| Starts | Section | Say |
|---|---|---|
| 0:00 | Title | "This is DeviceMesh. Spare phones, one mesh." |
| 0:05 | Setup | "Every phone has a processor, a camera and a mic. Here, one phone starts a mesh, with a join code you can rotate." |
| 0:13 | Discovery, security | "The tablet finds it on the local network, and joins by scanning the code. Now the M thirteen. I type a wrong code on purpose... and it's refused. The code itself never travels over the network. With the right one, it joins, and from then on, every message is encrypted." |
| 0:43 | Capabilities | "Each phone tells the coordinator what it can do: cores, speed, battery, sensors, and which AI models it has. Security, including that rejected attempt, and every event, stay visible." |
| 0:59 | Privacy | "And the owner decides what's shared. Camera, microphone and compute are separate switches." |
| 1:09 | Vision | "Now, one phone sees, and the mesh computes. The tablet streams its camera, and object detection runs on whichever phone can answer first, about seven frames a second. Here, that's mostly the OnePlus, the fastest phone, with the others picking up the rest. And with the front camera... me." |
| 1:35 | Sound | "Same idea with sound. The M thirteen's microphone streams, and the OnePlus labels what it hears, live. Speech... and clapping." |
| 1:48 | Mesh Scene | "Mesh Scene puts it together. One app, three devices: the tablet's camera, the M thirteen's microphone, and the mesh's processors. Every event says which device sensed it, and which one computed it." |
| 2:06 | Sentry | "And because the mesh can see and hear at once, it can act on it. Sentry waits until the camera sees a person, and the microphone hears a voice, or a loud clap. Then it raises one combined alert, with a snapshot. It's processed only on these phones. No server." |
| 2:34 | Sensor failover | "Turn off the tablet's camera, and the stream moves to the M thirteen." |
| 2:42 | Wi-Fi drop | "Now the M thirteen loses Wi-Fi. Within a few seconds, the mesh notices, and its streams move over to the tablet. When the Wi-Fi's back, the M thirteen rejoins on its own." |
| 3:02 | Bench | "For batch work, a hundred recorded frames are split across all three phones. The table shows each phone's share of the work, and what it cost in battery." |
| 3:26 | Kill test | "Now the hard part: I cut a phone off in the middle of a run. The mesh notices in about three seconds, and re-runs its frames on the others. Nothing lost: a hundred out of a hundred." |
| 3:41 | Scaling | "On the same dataset: twelve point seven frames a second on one phone, seventeen point nine on three." |
| 3:48 | Background | "Phones stay in the mesh in the background, too. A foreground service keeps them connected while you use other apps." |
| 3:59 | Settings | "Encryption is on by default, and the app shows what it costs." |
| 4:08 | Takeover | "And the last test. What if the coordinator itself dies? I force-stop it..." |
| 4:15 | Takeover | "And in about three seconds, the M thirteen takes over." |
| 4:22 | Rejoin | "When the old coordinator comes back, it sees the new one, and one tap rejoins it as a worker." |
| 4:34 | End | "DeviceMesh. Spare phones, one mesh. No server, no cloud." |
