package com.example.convoy_mesh;

import android.net.wifi.p2p.WifiP2pManager;
import android.os.Build;
import android.os.Handler;
import io.flutter.plugin.common.*;
import java.util.*;

import static com.example.convoy_mesh.DnsGenerationProbe.*;

// Host-only inputs to the real adapter. The clock advances without sleeping.
public final class P1Probe {
    static final String L = "T1.L1.", C = "T1.C1.";
    static final String CANARY = "fixture-secret-never-export";
    static class Radio extends WifiP2pManager {
        DnsSdServiceResponseListener service;
        DiscoveryStateListener held;
        ActionListener cancel;
        int stateCode = 2, reads;
        boolean mixed;
        @Override public void setDnsSdResponseListeners(Channel c, DnsSdServiceResponseListener s,
                                                        DnsSdTxtRecordListener t) {
            service = s;
            super.setDnsSdResponseListeners(c, s, t);
        }
        @Override public void requestDiscoveryState(Channel c, DiscoveryStateListener l) {
            reads++;
            trace.add("state");
            if (stateCode == -1) throw new SecurityException(CANARY);
            if (stateCode == -2) held = l;
            else l.onDiscoveryStateAvailable(stateCode);
        }
        @Override public void clearLocalServices(Channel c, ActionListener a) {
            super.clearLocalServices(c, a);
            a.onSuccess();
        }
        @Override public void clearServiceRequests(Channel c, ActionListener a) {
            super.clearServiceRequests(c, a);
            if (mixed) throw new IllegalStateException(CANARY);
            a.onSuccess();
        }
        @Override public void stopPeerDiscovery(Channel c, ActionListener a) {
            super.stopPeerDiscovery(c, a);
            if (mixed) a.onFailure(2);
            else a.onSuccess();
        }
        @Override public void cancelConnect(Channel c, ActionListener a) {
            super.cancelConnect(c, a);
            if (mixed) cancel = a;
            else a.onSuccess();
        }
    }

    static Object call(Phone p, String method, Map<String,?> args) {
        var request = p.codec.encodeMethodCall(new MethodCall(method, args));
        var responses = new ArrayList<>();
        p.adapter.onMethodCall(p.codec.decodeMethodCall(request.flip()), new MethodChannel.Result() {
            public void success(Object data) {
                responses.add(p.codec.decodeEnvelope(p.codec.encodeSuccessEnvelope(data).flip()));
            }
            public void error(String c, String m, Object d) { throw new AssertionError(method); }
            public void notImplemented() { throw new AssertionError(method); }
        });
        check(responses.size() == 1);
        return responses.get(0);
    }
    static Phone armed() {
        var p = new Phone();
        p.m.device.deviceAddress = CANARY;
        check(call(p, "p1Read", null) == null);
        check(Boolean.TRUE.equals(call(p, "p1Arm", null)));
        return p;
    }
    static Map<?,?> read(Phone p) {
        var m = (Map<?,?>)call(p, "p1Read", null);
        for (var e : m.entrySet()) {
            check(e.getValue() instanceof Integer);
            String key = (String)e.getKey();
            check(key.matches("[a-zA-Z0-9._]+") && !key.contains(CANARY)
                && !key.contains(PRIVATE) && !key.contains(p.id));
        }
        return m;
    }
    static void expect(Map<?,?> m, String key, int n) {
        if (!Integer.valueOf(n).equals(m.get(key))) throw new AssertionError(key);
    }
    static void one(Map<?,?> m, String... keys) {
        for (var key : keys) expect(m, key, 1);
    }
    // A stale callback must not even inspect TXT contents.
    static final Map<String,String> POISON = new AbstractMap<>() {
        public Set<Entry<String,String>> entrySet() { throw new AssertionError(); }
        public String get(Object key) { throw new AssertionError(); }
    };
    static void ingress() {
        Build.VERSION.SDK_INT = 29;
        var p = armed();
        var h = armed();
        h.start(true, PRIVATE);
        p.start(false, PRIVATE);
        p.raw();
        check(p.peers == 0 && p.m.dial == null);
        var before = read(p);
        one(before, L+"installed", L+"query.call", L+"query.accepted", L+"state.started");
        expect(before, L+"txt.in", 0);
        expect(before, L+"svc.in", 0);
        check(p.m.trace.indexOf("state") > p.m.trace.indexOf("discover"));
        var old = p.m.txt;
        var oldService = p.m.service;
        p.call("discoverPeers");
        old.onDnsSdTxtRecordAvailable(CANARY, POISON, p.m.device);
        oldService.onDnsSdServiceAvailable(CANARY, CANARY, p.m.device);
        var live = p.m.txt;
        var service = p.m.service;
        service.onDnsSdServiceAvailable(CANARY, CANARY, p.m.device);
        live.onDnsSdTxtRecordAvailable(h.m.ad.domain, Map.of("room", "b".repeat(16)), p.m.device);
        check(p.peers == 0 && p.m.dial == null && p.count("dnsTxt/different/-1") == 1);
        p.deliver(live, h.m.ad);
        check(p.peers == 1 && p.peer != null && p.m.dial == null);
        p.call("connectPeer");
        live.onDnsSdTxtRecordAvailable(CANARY, POISON, p.m.device);
        p.m.dial.onSuccess();
        p.formed(false);
        live.onDnsSdTxtRecordAvailable(CANARY, POISON, p.m.device);
        p.m.stateCode = 1;
        p.stop(false);
        p.start(false, PRIVATE);
        live.onDnsSdTxtRecordAvailable(CANARY, POISON, p.m.device);
        check(p.peers == 0 && p.count("connect/call/-1") == 1 && p.count("dnsTxt/match/-1") == 1);
        String q = "T1.L2.";
        var m = read(p);
        one(m, L+"txt.in", L+"txt.revision_stale", L+"svc.revision_stale",
            q+"svc.ok", q+"txt.discovery_off", q+"txt.group_formed",
            q+"txt.session_inactive", "T1.final.stopped");
        expect(m, "partial", 0);
        expect(m, q+"txt.during", 2);
        expect(m, q+"txt.in", 5);
        expect(m, q+"txt.ok", 2);
        expect(m, q+"txt.sent", 2);
        expect(m, "T2.L1.txt.in", 0);
        p.stop(false);
        h.stop(false);
        System.out.println("PASS API29: zero, service/TXT revision, discovery off, formed, late origin, STARTED/STOPPED");
        System.out.println("PASS raw and mismatch excluded, one consented dial after match, no stale TXT access");
    }

    static void cleanup() {
        var p = armed();
        p.m.stateCode = -2;
        p.start(false, PRIVATE);
        var pending = p.m.held;
        one(read(p), L+"state.pending");
        Handler.advance(1501);
        one(read(p), L+"state.timeout");
        pending.onDiscoveryStateAvailable(2);
        p.m.stateCode = -1;
        p.m.mixed = true;
        var mark = Handler.now;
        p.stop(false);
        check(Handler.now == mark && p.stopped == 1 && p.m.reads == 2);
        var order = p.m.trace;
        check(order.subList(order.size()-6, order.size()).equals(
            List.of("clearLocal","clearReq","stopDiscovery","cancel","remove","count")));
        Handler.advance(1501);
        one(read(p), L+"state.late_started", "T1.final.error",
            C+"clearLocalServices.ack", C+"clearServiceRequests.error",
            C+"stopPeerDiscovery.rejected", C+"cancelConnect.timeout", C+"closed",
            "T1.removeGroup.accepted", "T1.cleanupCheck.absent");
        p.start(false, PRIVATE);
        p.m.cancel.onSuccess();
        one(read(p), C+"cancelConnect.late_ack", "T2.L1.state.error");
        p.m.stateCode = 7;
        p.stop(false);
        Handler.advance(1501);
        one(read(p), "T2.final.unknown", "T2.C1.cancelConnect.timeout");
        check(p.stopped == 2);
        var closed = armed();
        closed.m.stateCode = -2;
        closed.start(false, PRIVATE);
        var delayed = closed.m.held;
        closed.stop(false);
        delayed.onDiscoveryStateAvailable(2);
        closed.m.held.onDiscoveryStateAvailable(1);
        one(read(closed), L+"state.late_started", "T1.final.late_stopped");
        Build.VERSION.SDK_INT = 28;
        var legacy = armed();
        legacy.start(false, PRIVATE);
        legacy.stop(false);
        check(legacy.m.reads == 0);
        one(read(legacy), L+"state.unsupported", "T1.final.unsupported");
        Build.VERSION.SDK_INT = 35;
        System.out.println("PASS API28 fallback, unknown/error/timeout and late state, ordered cleanup, ACK/error/refusal/missing/late, Stop unchanged");
    }

    static void coverage() {
        var p = armed();
        p.start(false, PRIVATE);
        p.adapter.onCancel(null);
        p.m.txt.onDnsSdTxtRecordAvailable(CANARY, Map.of("room", CANARY), p.m.device);
        p.adapter.onListen(null, p);
        one(read(p), L+"txt.sink");
        for (int i=0; i<160; i++) p.m.txt.onDnsSdTxtRecordAvailable(CANARY, Map.of(), p.m.device);
        var m = read(p);
        expect(m, L+"txt.in", 161);
        expect(m, L+"txt.ok", 161);
        int sent = (int)m.get(L+"txt.sent");
        check(sent > 0 && sent < 160 && sent == p.count("dnsTxt/otherDomain/-1"));
        expect(m, L+"txt.budget", 160-sent);
        check(p.m.dial == null && p.peers == 0);
        p.call("stopAll");
        check(Boolean.TRUE.equals(call(p, "p1Clear", null)) && call(p, "p1Read", null) == null);
        var local = armed();
        local.id = "localOnly";
        local.code = PRIVATE;
        local.epoch = 1;
        call(local, "startSharedOutingRadio", Map.of("sessionId",local.id,"observe",false,"p1Turn",1));
        local.call("discoverPeers");
        local.m.txt.onDnsSdTxtRecordAvailable(CANARY, Map.of(), local.m.device);
        local.call("stopAll");
        check(local.obs.isEmpty() && local.stopped == 1);
        one(read(local), L+"txt.in", L+"txt.off");
        Handler.advance(240001);
        expect(read(local), "partial", 1);
        System.out.println("PASS closed sink, native budget, no P9 emission when off, bounded integer-only private read, expiry and clear");
    }
    public static void main(String[] args) {
        ingress();
        cleanup();
        coverage();
    }
}
