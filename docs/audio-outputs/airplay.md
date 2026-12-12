# AirPlay devices/speakers

OwnTone will discover the AirPlay devices available on your network. For
devices that are password-protected, the device's AirPlay name and password
must be given in the configuration file. See the sample configuration file
for the syntax.

If your Apple TV requires device verification (always required by Apple TV4 with
tvOS 10.2) then you can do that through Settings > Remotes & Outputs in the web
interface: Select the device and then enter the PIN that the Apple TV displays.

If your speaker is silent when you start playback, and there is no obvious error
message in the log, you can try disabling ipv6 in the config. Some speakers
announce that they support ipv6, but for some reason don't work with OwnTone.

If the speaker becomes unselected when you start playback, and you in the log
see "ANNOUNCE request failed in session startup: 400 Bad Request", then try
the Apple Home app > Allow Speakers & TV Access > Anyone On the Same Network
(or Everyone).

## Sample rate and bit depth

By default OwnTone streams to AirPlay devices as ALAC 16 bit/44.1 kHz. AirPlay 2
devices, like the HomePod, also accept 48 kHz and 24 bit. You can choose this
per device in the configuration file:

```conf
airplay "Living Room" {
	sample_rate = 48000     # 44100 (default) or 48000
	bits_per_sample = 24    # 16 (default) or 24
}
```

48 kHz avoids a resampling step when your source is already 48 kHz, which
is typical for audio from a PC or a sound card written to a
[pipe](../library.md#pipes-for-eg-multiroom-with-shairport-sync).
24 bit only helps if the source has more than 16 bits, for example a pipe
with `pipe_bits_per_sample = 32`. Both settings apply to AirPlay 2 only.
