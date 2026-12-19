require 'mkmf'

# インクルードパス (miniaudio.h 非依存・zenoo_audio_host.h のみ参照)
$INCFLAGS << " -I../../include -I."

# ソースファイル (単一コンパイル単位)
$srcs = ["zenoo_synth_all.c"]

unless Gem.win_platform?
  $libs << " -lm"
end

create_makefile('zenoo_synth/zenoo_synth')
