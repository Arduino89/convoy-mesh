#!/usr/bin/env bash
# Run from repository root with the pre-existing field50 kit, offline.
# KIT contains kotlinc/, androidx-core.jar, junit-4.13.2.jar and hamcrest-core-1.3.jar.
set -euo pipefail
: "${KIT:?field50 kit}" "${ANDROID_HOME:?SDK 36}" "${FLUTTER_ROOT:?Flutter 3.47.4}"
export JAVA_OPTS="-Xmx850m -XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2"
d=docs/outdoor-53
u=ConvoyMeshApp/android/app/src/test/kotlin/com/example/convoy_mesh
work=$(FIELD_SQL=1 bash experiments/wifi_direct_offline_lab/field50/prepare.sh "$PWD/ConvoyMeshApp" "$KIT")
cp=$(cat "$work/cp")
javac -cp "$cp" -d "$work/probe" "$d/RadioProbe.java"
java -cp "$work/probe:$cp" com.example.convoy_mesh.RadioProbe
cp="$cp:$KIT/junit-4.13.2.jar:$KIT/hamcrest-core-1.3.jar"
"$KIT/kotlinc/bin/kotlinc" -jvm-target 17 -cp "$cp" -Xfriend-paths="${cp%%:*}" \
  -d "$work/jvm" "$u/SharedOutingIntegrationTest.kt"
javac -cp "$cp" -d "$work/jvm" "$d/Subset.java"
java -Xmx1g -XX:ActiveProcessorCount=2 -cp "$work/jvm:$cp" Subset \
  forwardingTheCodeDoesNotDelegateSasToTheRequester \
  thirdMemberNeedsBothApprovalsWhilePairStaysAuthenticated \
  threeIndependentLinksDuringBacklogAndAfterOwnerLoss \
  detachedMembersRelayAndDelegateWithoutTheCreatorOrAdditionalTrustRoots \
  liveWithdrawalReceiptsOnlyFollowAnAuthorityCommit \
  expiredInnerDoesNotTakeDownFreshRelay
