Lunar Lieutenant 45-Track Soundtrack Directory
==============================================
Place generated .mp3, .ogg, or .wav files matching the track IDs in data/music_manifest.json
(01_menu_orbital_bridge.mp3 through 45_siege_event_horizon.mp3) in this folder.

To generate all 45 Moonbase Commander-inspired neural tracks automatically via Google Lyria
(requires Gemini API Paid Tier enabled at https://aistudio.google.com/spend):

  powershell -ExecutionPolicy Bypass -File tools/generate_soundtrack_45.ps1
  powershell -ExecutionPolicy Bypass -File tools/generate_soundtrack_45.ps1 -Compact   # 30s loops (~$0.04/track)

AudioController.gd automatically detects, shuffles, crossfades (1.5s), and VoiceAI-ducks (-5.5 dB)
any tracks present here or in user://music/.
