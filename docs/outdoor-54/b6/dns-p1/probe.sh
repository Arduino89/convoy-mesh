#!/usr/bin/env bash
# From +54 root: bash probe.sh <field50 cp file> <original B6 proof directory>.
# Extend only test doubles; compile the SDK-checked production classes separately.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cp=$(cat "${1:?field50 cp file}")
proof=${2:?B6 proof directory}
src=experiments/wifi_direct_offline_lab/field50/fake/android
out=$(mktemp -d "${TMPDIR:-/tmp}/convoy-dns-p1.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
# The host manager lacks API 29. Use the same binary signature as the SDK.
sed '/public interface ChannelListener/i\
public interface DiscoveryStateListener { void onDiscoveryStateAvailable(int state); }\
public void requestDiscoveryState(Channel c, DiscoveryStateListener l) { throw new AssertionError(); }
' "$src/net/wifi/p2p/WifiP2pManager.java" >"$out/WifiP2pManager.java"
sed 's/System.nanoTime()\/1000000/Handler.now/' "$src/os/SystemClock.java" >"$out/SystemClock.java"
# Reuse B6 Phone, codec, broadcasts, peer checks and consent path. The original
# assumes a null cleanup listener. Only this copy opts into the diagnostic run.
sed -e 's/Manager extends WifiP2pManager/Manager extends P1Probe.Radio/' \
    -e '/check(listener == null);/d' \
    -e 's/"observe",true/"observe",true,"p1Turn",epoch/' \
    "$proof/DnsGenerationProbe.java" >"$out/DnsGenerationProbe.java"
javac -cp "$cp" -d "$out" "$out"/*.java "$here/P1Probe.java"
java -cp "$out:$cp" com.example.convoy_mesh.P1Probe
