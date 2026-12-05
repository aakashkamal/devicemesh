# Voice-over for the demo video (4:54)

The edited video (`~/Movies/DeviceMesh-demo.mp4`) is silent. Read this over it at a calm pace, about 150 words a
minute. Each block is timed to fit its section; the times are when the section starts.

**How to record:** play the video muted on the Mac, start a voice recording (QuickTime → File → New Audio Recording,
or the phone's recorder held at the same distance), press play on both together and read along, starting
at 0:00 with the first line. Small drift is fine; the edit can shift a line by a second or two. Quiet room,
phone or Mac about 20 cm from your mouth, no music.

| Starts | Section | Say |
|---|---|---|
| 0:00 | Title | "DeviceMesh. Spare phones, one mesh." |
| 0:03 | Setup | "Phones around us each have a processor, a camera and a microphone, but every app treats them as islands. Here, one phone starts a mesh and shows a one-time code." |
| 0:15 | Discovery, security | "The tablet finds the mesh on the local network and joins by scanning the code. The M13 tries a wrong code and is refused; the code itself never crosses the network. With the right code it joins, and from then on every message is encrypted with AES-256-GCM." |
| 0:45 | Capabilities | "Each phone tells the coordinator what it can do: cores, speed, battery, sensors and AI models. Security and every event are visible on the coordinator." |
| 1:01 | Privacy | "Owners decide what is shared. Camera, microphone and compute are separate switches, enforced on both ends." |
| 1:11 | Vision | "Now one phone sees and the mesh computes. The tablet streams its camera; object detection runs on whichever phone will answer first, about seven frames a second, with the back camera or the front." |
| 1:39 | Sound | "The same with a microphone on another phone: the M13 listens, and the mesh classifies the sound live. Speech, clapping, music." |
| 1:59 | Mesh Scene | "Mesh Scene is one app running across three devices: the tablet's camera, the M13's microphone, and the mesh's processors. Every event says which device sensed it and which computed it." |
| 2:17 | Sentry | "Because the mesh fuses senses across devices, it can act on them. When the camera sees a person and the microphone hears a voice, or a loud noise like a clap, Sentry raises one alert with a snapshot. Nothing leaves the room." |
| 2:45 | Sensor failover | "If a phone stops sharing its camera, the stream moves to another phone in about a second." |
| 2:52 | Wi-Fi drop | "And if a phone drops off Wi-Fi, the mesh notices within seconds. The M13's camera and microphone move to the tablet, and the M13 rejoins by itself when its Wi-Fi is back." |
| 3:17 | Bench | "Batch work: a hundred recorded frames split across all three phones, about twenty frames a second, faster than any one alone. Cut a phone off in the middle of a run: the mesh detects it in three seconds and re-runs its frames on the others. Nothing is lost. Then the same work with one, two and three phones." |
| 3:59 | Background | "Phones stay in the mesh in the background, kept alive by a foreground service." |
| 4:15 | Settings | "Encryption is on by default, with live measurements of what it costs." |
| 4:25 | Takeover | "Even the coordinator can fail. Force-stop it, and another phone takes over in about three seconds. When the old coordinator comes back, it finds the new one and rejoins as a worker." |
| 4:49 | End | "DeviceMesh: phones that cooperatively become one computer. No server, no cloud." |
