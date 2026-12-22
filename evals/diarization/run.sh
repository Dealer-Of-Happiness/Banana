#!/bin/zsh
# Speaker diarization on synthetic conversations: how the numbers quoted for
# the "speaker names" decision (December 2026) were made. Nothing here is
# part of the app.
#
# Needs: macOS with `say` voices for German and English, Xcode, and a
# checkout of FluidAudio (Apache-2.0) built with
#   swift build -c release --product fluidaudiocli
# The LS-EEND models (MIT) are downloaded by that tool on first use.
#
# Usage: run.sh /path/to/fluidaudiocli WORKDIR
set -e
CLI=$1
WORK=$2
HERE=${0:a:h}
mkdir -p $WORK/clean $WORK/degraded $WORK/out-clean $WORK/out-degraded
python3 $HERE/synth.py $WORK/clean
xcrun swiftc -O $HERE/degrade.swift -o $WORK/degrade
for f in $WORK/clean/*.wav; do
  b=${f:t:r}
  # Background noise only, then a reverberant room with the phone further away.
  $WORK/degrade $f $WORK/degraded/${b}_noisy.wav smallRoom 0 15 1.0 > /dev/null
  $WORK/degrade $f $WORK/degraded/${b}_room.wav largeRoom 45 20 0.4 > /dev/null
  cp $WORK/clean/$b.truth.json $WORK/degraded/${b}_noisy.truth.json
  cp $WORK/clean/$b.truth.json $WORK/degraded/${b}_room.truth.json
done
for variant in dihard2 dihard3 callhome ami; do
  for set in clean degraded; do
    for f in $WORK/$set/*.wav; do
      $CLI lseend $f --variant $variant --step-size 500 --output $WORK/out-$set/${f:t:r}.$variant.json > /dev/null 2>&1 || echo "failed: $f $variant"
    done
  done
done
python3 $HERE/evaluate.py $WORK/clean $WORK/out-clean
python3 $HERE/evaluate.py $WORK/degraded $WORK/out-degraded
