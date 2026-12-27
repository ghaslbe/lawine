#!/bin/zsh
# Rohdateien -> spielfertige Klaenge in audio/   Aufruf: prep_audio.sh [name ...] (ohne Namen: alle)
cd "$(dirname "$0")/../audio" || exit 1
W=("$@"); want() { (( ${#W} == 0 )) || (( ${W[(Ie)$1]} )) }
A=(-ar 44100 -ac 2 -c:a pcm_s16le)
for n in carve glide ice wind grind boost crowd; do want $n && (   # nahtlose Schleifen: Ende in den Anfang blenden
  D=$(ffprobe -v error -show_entries format=duration -of csv=p=0 raw/$n.wav); X=1; L="loudnorm=I=-20:TP=-2:LRA=7"
  [[ $n == ice ]] && L="acompressor=threshold=-30dB:ratio=6:attack=2:release=60:makeup=8,volume=8dB,alimiter=limit=0.8:level=false"   # Kratzen muss durch die Musik dringen
  E=$((D-0.3))
  ffmpeg -v error -y -i raw/$n.wav -filter_complex "[0]atrim=0.3:${E},asetpts=N/SR/TB,asplit=2[a][b];[a]atrim=$X,asetpts=N/SR/TB[m];[b]atrim=0:${X},asetpts=N/SR/TB[h];[m][h]acrossfade=d=${X}:c1=qsin:c2=qsin,${L}" $A $n.wav ) & done
for n in jump land crash uber trick railhit; do want $n && (   # Stille am Anfang weg, Spitze auf -2 dB, ausblenden
  ffmpeg -v error -y -i raw/$n.wav -af "silenceremove=start_periods=1:start_threshold=-38dB,areverse,silenceremove=start_periods=1:start_threshold=-50dB,afade=t=in:d=0.12,areverse" $A tmp_$n.wav
  P=$(ffmpeg -hide_banner -i tmp_$n.wav -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \(.*\) dB/\1/p')
  ffmpeg -v error -y -i tmp_$n.wav -af "volume=$((-2-P))dB" $A $n.wav; rm tmp_$n.wav ) & done
for n in musik1 musik2 musik3 menue; do want $n && ffmpeg -v error -y -i raw/$n.wav -af "loudnorm=I=-15:TP=-1.5" -ar 44100 -c:a aac_at -b:a 224k $n.m4a & done
wait
