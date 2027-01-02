package com.example.convoy_mesh;

import android.content.Context;
import android.net.wifi.p2p.WifiP2pManager;
import android.net.wifi.p2p.WifiP2pGroup;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import io.flutter.plugin.common.*;
import java.util.*;

// Real adapter and MethodChannel codec on field50 host doubles.
public final class StopProbe extends Context {
    enum Mode { OFF, ON, SEALED }
    enum Group { ABSENT, BUSY_ABSENT, STILL_PRESENT, NO_REPLY }

    static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    final class Manager extends WifiP2pManager {
        @Override public Channel initialize(Context c, Looper l, ChannelListener cb) {
            return new Channel() { @Override public void close() { trace.add("close"); } };
        }
        void listener(ActionListener a, boolean reject) {
            check((a != null) == (mode == Mode.ON));
            if (a != null) {
                if (reject) a.onFailure(0); else a.onSuccess();
            }
        }
        @Override public void clearLocalServices(Channel c, ActionListener a) {
            super.clearLocalServices(c, a);
            listener(a, false);
        }
        @Override public void clearServiceRequests(Channel c, ActionListener a) {
            super.clearServiceRequests(c, a);
            check((a != null) == (mode == Mode.ON));
            if (group == Group.BUSY_ABSENT) throw new IllegalStateException("synthetic cleanup error");
            listener(a, false);
        }
        @Override public void stopPeerDiscovery(Channel c, ActionListener a) {
            super.stopPeerDiscovery(c, a);
            listener(a, false);
        }
        @Override public void cancelConnect(Channel c, ActionListener a) {
            super.cancelConnect(c, a);
            listener(a, true);
        }
        @Override public void removeGroup(Channel c, ActionListener a) {
            trace.add("remove");
            if (group == Group.BUSY_ABSENT) a.onFailure(2); else a.onSuccess();
        }
        @Override public void requestGroupInfo(Channel c, GroupInfoListener l) {
            trace.add("check");
            if (group != Group.NO_REPLY)
                l.onGroupInfoAvailable(group == Group.STILL_PRESENT ? new WifiP2pGroup() : null);
        }
    }

    final Mode mode;
    Group group;
    final Manager manager = new Manager();
    final ConvoyWifiDirectLabAdapter adapter = new ConvoyWifiDirectLabAdapter(this);
    StopProbe(Mode mode, Group group) { this.mode = mode; this.group = group; }
    @Override public Object getSystemService(String key) {
        return "wifip2p".equals(key) ? manager : super.getSystemService(key);
    }

    List<Object> call(String name, Map<String,?> args) {
        var codec = StandardMethodCodec.INSTANCE;
        var request = codec.encodeMethodCall(new MethodCall(name, args));
        var responses = new ArrayList<>();
        adapter.onMethodCall(codec.decodeMethodCall(request.flip()), new MethodChannel.Result() {
            public void success(Object data) {
                if (name.equals("stopAll")) manager.trace.add("done");
                responses.add(codec.decodeEnvelope(codec.encodeSuccessEnvelope(data).flip()));
            }
            public void error(String code, String message, Object details) {
                manager.trace.add(code);
                responses.add(code);
            }
            public void notImplemented() { responses.add("NOT_IMPLEMENTED"); }
        });
        return responses;
    }

    void run() {
        var args = new HashMap<String,Object>();
        args.put("sessionId", "turn1");
        args.put("hostCode", "a".repeat(16));
        for (String retired : List.of("startBackgroundLab", "enableLabLocation", "advertiseConvoyName",
                "createInviteKey", "deriveInviteKey", "sealLabAead", "openLabAead")) {
            check(call(retired, args).equals(List.of("NOT_IMPLEMENTED")));
        }
        check(call("discoverPeers", args).equals(List.of("P2P_OPERATION_IN_PROGRESS")));
        check(call("createOwnerGroup", args).equals(List.of("P2P_HOST_SESSION_REQUIRED")));
        check(receiver == null && manager.create == null);
        ConvoyForegroundService.INSTANCE.setRunning(false);
        check(call("startSharedOutingRadio", args).equals(List.of("OUTING_RUNTIME_REQUIRED")));
        ConvoyForegroundService.INSTANCE.setRunning(true);
        if (mode != Mode.OFF) {
            check(call("p1Arm", Map.of()).equals(List.of(true)));
            args.put("p1Turn", 1);
        }
        check(call("startSharedOutingRadio", args).equals(List.of(true)));
        var other = Map.of("sessionId", "other", "hostCode", "a".repeat(16));
        check(call("discoverPeers", other).equals(List.of("P2P_OPERATION_IN_PROGRESS")));
        check(call("createOwnerGroup", other).equals(List.of("P2P_HOST_SESSION_REQUIRED")));
        check(receiver == null && manager.create == null);
        var pending = call("createOwnerGroup", args);
        check(pending.isEmpty() && manager.create != null && receiver != null);
        if (mode == Mode.SEALED) check(call("p1Seal", Map.of()).equals(List.of(true)));

        manager.trace.clear();
        var stopped = call("stopAll", args);
        check(receiver == null && pending.equals(List.of("CONNECT_CANCELLED")));
        if (group != Group.ABSENT) check(stopped.isEmpty());
        manager.create.onSuccess(); // stale success cannot resurrect the session
        Handler.advance(6000);
        check(pending.equals(List.of("CONNECT_CANCELLED")));
        boolean absent = group == Group.ABSENT || group == Group.BUSY_ABSENT;
        check(stopped.equals(absent ? List.of(true) : List.of("P2P_CLEANUP_INCOMPLETE")));
        var exact = new ArrayList<>(List.of("CONNECT_CANCELLED", "clearLocal", "clearReq",
                                          "stopDiscovery", "cancel", "remove"));
        if (group == Group.BUSY_ABSENT) exact.add("remove");
        exact.addAll(Collections.nCopies(absent ? 1 : 4, "check"));
        exact.add("close");
        exact.add(absent ? "done" : "P2P_CLEANUP_INCOMPLETE");
        if (!manager.trace.equals(exact)) throw new AssertionError(manager.trace);
        var read = call("p1Read", Map.of());
        check(read.size() == 1);
        if (mode == Mode.OFF) check(read.get(0) == null);
        else {
            var book = (Map<?,?>)read.get(0);
            if (mode == Mode.ON) {
                for (String key : List.of("clearLocalServices.ack",
                        group == Group.BUSY_ABSENT ? "clearServiceRequests.error" : "clearServiceRequests.ack",
                        "stopPeerDiscovery.ack", "cancelConnect.rejected", "closed"))
                    check(Integer.valueOf(1).equals(book.get("T1.C1." + key)));
            } else check(book.keySet().stream().noneMatch(k -> k.toString().startsWith("T1.C1.")));
        }
        var observed = mode + " " + group + " " + manager.trace;
        if (!absent) {
            // pendingCleanup fences all instances until the same Stop can prove absence.
            group = Group.ABSENT;
            check(call("stopAll", args).equals(List.of(true)));
        }
        System.out.println("PASS " + observed);
    }
    public static void main(String[] args) {
        Build.VERSION.SDK_INT = 28;
        for (Mode mode : Mode.values()) for (Group group : Group.values()) new StopProbe(mode,group).run();
    }
}
