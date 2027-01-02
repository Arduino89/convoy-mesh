package com.example.convoy_mesh;

import android.content.Context;
import android.content.Intent;
import android.net.wifi.p2p.WifiP2pManager;
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceInfo;
import android.os.Handler;
import io.flutter.plugin.common.*;
import java.util.*;

// Real +54 adapter and codec. Android callback delivery, scan lists, time of
// each start/stop and connection info are inputs, not RF, OS or Dart results.
// All values are synthetic. Only normalized stage/outcome/value are compared.
public final class DnsGenerationProbe {
    static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    static final String PUBLIC = "inv-" + (6 * 7), PRIVATE = "a".repeat(16);
    static final class Manager extends WifiP2pManager {
        Channel listening;
        boolean throwClear;
        int clearFaults;
        @Override public void setDnsSdResponseListeners(Channel c, DnsSdServiceResponseListener s,
                                                        DnsSdTxtRecordListener t) {
            listening = c;
            super.setDnsSdResponseListeners(c, s, t);
        }
        @Override public void clearServiceRequests(Channel c, ActionListener listener) {
            check(listener == null);
            if (throwClear) { clearFaults++; throw new IllegalStateException(); }
            super.clearServiceRequests(c, listener);
        }
    }

    static final class Phone extends Context implements EventChannel.EventSink {
        final Manager m = new Manager();
        @Override public Object getSystemService(String key) {
            return "wifip2p".equals(key) ? m : super.getSystemService(key);
        }
        final ConvoyWifiDirectLabAdapter adapter = new ConvoyWifiDirectLabAdapter(this, () -> false);
        final StandardMethodCodec codec = StandardMethodCodec.INSTANCE;
        final List<String> obs = new ArrayList<>();
        int epoch, peers, stopped;
        String id, peer, code;
        Phone() {
            adapter.onListen(null, this);
            m.devices.devices.add(m.device);
        }
        public void endOfStream() { throw new AssertionError(); }
        public void error(String code,String message,Object details) { throw new AssertionError(); }
        public void success(Object data) {
            var e = (Map<?,?>)codec.decodeEnvelope(codec.encodeSuccessEnvelope(data).flip());
            if ("peers_updated".equals(e.get("type"))) {
                peers = (Integer)e.get("peer_count");
                peer = peers==1 ? (String)((Map<?,?>)((List<?>)e.get("peers")).get(0)).get("peer_id") : null;
            }
            if (!"p9_observation".equals(e.get("type"))) return;
            check(id.equals(e.get("session_id")));
            obs.add(e.get("stage")+"/"+e.get("outcome")+"/"+e.get("value"));
        }
        void call(String method) {
            var args = method.equals("connectPeer") ?
                    Map.of("sessionId",id,"peerId",peer,"userConsented",true) :
                    Map.of("sessionId",id,"hostCode",code,"observe",true);
            var bytes = codec.encodeMethodCall(new MethodCall(method,args));
            adapter.onMethodCall(codec.decodeMethodCall(bytes.flip()),new MethodChannel.Result() {
                public void success(Object value) {
                    if (method.equals("stopAll")) { check(Boolean.TRUE.equals(value)); stopped++; }
                }
                public void notImplemented() { throw new AssertionError(); }
                public void error(String c,String message,Object details) { throw new AssertionError(method+" "+c); }
            });
        }
        void reject(String previousPeer, String expected) {
            var args = Map.of("sessionId",id,"peerId",previousPeer,"userConsented",true);
            var bytes = codec.encodeMethodCall(new MethodCall("connectPeer",args));
            var errors = new ArrayList<String>();
            adapter.onMethodCall(codec.decodeMethodCall(bytes.flip()),new MethodChannel.Result() {
                public void success(Object value) { throw new AssertionError(); }
                public void notImplemented() { throw new AssertionError(); }
                public void error(String c,String message,Object details) { errors.add(c); }
            });
            check(errors.equals(List.of(expected)));
        }
        int count(String row) { return Collections.frequency(obs,row); }
        void start(boolean owner, String hint) {
            check(stopped==epoch && m.ad==null);
            id = "turn"+(++epoch);
            code = hint;
            peers = -1;
            peer = null;
            call("startSharedOutingRadio");
            if (owner) {
                int n = count("advertisement/accepted/-1");
                call("createOwnerGroup");
                m.create.onSuccess();
                check(count("advertisement/accepted/-1")==n+1 && m.ad!=null && hint.equals(m.ad.txt.get("room")));
                formed(true);
            } else {
                int n = count("query/accepted/-1"), requests = count("add_request/accepted/-1");
                var channel = m.listening;
                call("discoverPeers");
                check(channel!=m.listening && count("query/accepted/-1")==n+1);
                check(count("dnsListener/accepted/-1")==n+1 && count("add_request/accepted/-1")==requests+1);
                check(peers==0 && m.txt!=null);
            }
        }
        void formed(boolean owner) {
            String role = owner ? "connectionInfo/owner/-1" : "connectionInfo/client/-1";
            int n = count(role);
            m.state.isGroupOwner=owner;
            m.state.groupFormed=true;
            info();
            check(count(role)==n+1);
        }
        void raw() {
            int n = count("requestPeers/received/1");
            receiver.onReceive(this, new Intent("android.net.wifi.p2p.PEERS_CHANGED"));
            check(count("requestPeers/received/1")==n+1);
        }
        void dial() {
            check(peer!=null && peers==1);
            int n=count("connect/call/-1");
            call("connectPeer");
            m.dial.onSuccess();
            check(count("connect/call/-1")==n+1);
            formed(false);
        }
        void deliver(WifiP2pManager.DnsSdTxtRecordListener target, WifiP2pDnsSdServiceInfo ad) {
            target.onDnsSdTxtRecordAvailable(ad.domain, ad.txt, m.device);
        }
        void stop(boolean busy) {
            int n = count("cleanupCheck/absent/-1");
            m.blockRemoval=busy;
            call("stopAll");
            if (busy) {
                Handler.advance(351);
                check(count("removeGroup/rejected/2")>=2 && count("removeGroup/busyRetry/-1")>=1);
            }
            check(stopped==epoch && count("cleanupCheck/absent/-1")==n+1);
        }
    }

    record Pair(Phone a, Phone b) {
        Pair() { this(new Phone(), new Phone()); }
        void warm(boolean failClear) {
            a.start(true, PUBLIC);
            b.start(false, PUBLIC);
            Handler.advance(1000);
            b.deliver(b.m.txt,a.m.ad);
            b.dial();
            check(b.count("dnsTxt/match/-1")==1 && b.count("requestPeers/filtered/1")==1);
            a.obs.clear(); b.obs.clear();
            a.m.state.groupFormed=false;
            a.receiver.onReceive(a,new Intent("android.net.wifi.p2p.STATE_CHANGED") {
                @Override public int getIntExtra(String key,int fallback) { return 1; }
            });
            check(a.count("state/disabled/-1")==1);
            a.stop(true);
            Handler.advance(4000-351);
            b.m.state.groupFormed=false;
            b.m.throwClear=failClear;
            b.stop(true);
            check(b.m.clearFaults==(failClear ? 1 : 0));
            b.m.throwClear=false;
        }
    }


    enum Mode { NONE, OLD, MISMATCH, LIVE }
    static List<List<String>> exercise(Mode mode, boolean failClear) {
        var p = new Pair();
        var a = p.a;
        var b = p.b;
        p.warm(failClear);
        Handler.advance(3000);
        // Same phase: two scans with no advertisement, then two owners
        // with no active listener. No autonomous RF in the Android doubles.
        a.start(false, PRIVATE);
        b.start(false, PRIVATE);
        var oldA = a.m.txt;
        var oldB = b.m.txt;
        Handler.advance(8000);
        a.raw(); b.raw();
        check(a.peers==0 && b.peers==0 && a.m.ad==null && b.m.ad==null);
        Handler.advance(8000);
        a.stop(false); b.stop(false);
        Handler.advance(2000);
        a.start(true, PRIVATE);
        b.start(true, PRIVATE);
        Handler.advance(8000);
        check(oldA==a.m.txt && oldB==b.m.txt);
        if (mode==Mode.OLD) {
            a.deliver(oldA,b.m.ad);
            b.deliver(oldB,a.m.ad);
        }
        check(a.peers==-1 && b.peers==-1);
        Handler.advance(24000);
        a.stop(false); b.stop(false);
        Handler.advance(4000);
        for (var c : List.of(a,b)) {
            var h = c==a ? b : a;
            var old = c==a ? oldA : oldB;
            h.start(true, PRIVATE);
            Handler.advance(4000);
            c.start(false, PRIVATE);
            check(old!=c.m.txt);
            Handler.advance(8000);
            c.raw();
            check(c.peers==0);
            switch (mode) {
                case NONE -> { }
                case OLD -> c.deliver(old,h.m.ad);
                case MISMATCH -> c.m.txt.onDnsSdTxtRecordAvailable(
                    h.m.ad.domain, Map.of("room","b".repeat(16)), c.m.device);
                case LIVE -> c.deliver(c.m.txt,h.m.ad);
            }
            if (mode==Mode.LIVE) {
                check(c.count("dnsTxt/match/-1")==1 && c.count("requestPeers/filtered/1")==1);
                c.dial();
            } else {
                check(c.peers==0 && c.count("requestPeers/filtered/1")==0);
                if (mode==Mode.MISMATCH) check(c.count("dnsTxt/different/-1")==1);
                else check(c.obs.stream().noneMatch(r -> r.startsWith("dnsTxt/")));
            }
            Handler.advance(8000);
            c.stop(false);
            Handler.advance(12000);
            h.stop(false);
            Handler.advance(4000);
        }
        for (var c : List.of(a,b)) {
            check(c.count("query/accepted/-1")==2 && c.count("advertisement/accepted/-1")==2);
            check(c.count("requestPeers/received/1")>=4 && c.count("requestPeers/filtered/0")>=4);
            check(c.count("connect/call/-1")== (mode==Mode.LIVE ? 1 : 0));
            check(c.count("connectionInfo/client/-1")== (mode==Mode.LIVE ? 1 : 0));
            check(c.obs.stream().noneMatch(r -> r.contains("/truncated/") || r.startsWith("dnsService/")));
        }
        return List.of(a.obs,b.obs);
    }
    // White-box control through the public native API. SharedOutingController
    // normally starts a fresh radio per attempt, not a second query in-place.
    static void revisionAndStop() {
        var c = new Phone();
        var h = new Phone();
        h.start(true, PRIVATE);
        c.start(false, PRIVATE);
        var old = c.m.txt;
        var channel = c.m.listening;
        c.deliver(old,h.m.ad);
        String oldPeer = c.peer;
        check(oldPeer!=null && c.peers==1);
        c.call("discoverPeers");
        check(c.peers==0 && c.m.txt!=old && c.m.listening==channel);
        check(c.count("add_request/accepted/-1")==1 && c.count("query/accepted/-1")==2);
        int n = c.obs.size();
        c.deliver(old,h.m.ad);
        check(c.obs.size()==n && c.peers==0);
        c.reject(oldPeer,"PEER_NOT_FOUND");
        var live = c.m.txt;
        c.deliver(live,h.m.ad);
        check(c.peers==1 && c.count("dnsTxt/match/-1")==2);
        c.stop(false);
        c.reject(oldPeer,"INVALID_SESSION");
        n = c.obs.size();
        c.deliver(live,h.m.ad);
        check(c.obs.size()==n);
        c.start(false, "b".repeat(16));
        n = c.obs.size();
        c.deliver(live,h.m.ad);
        check(c.obs.size()==n && c.peers==0);
        c.deliver(c.m.txt,h.m.ad);
        check(c.count("dnsTxt/different/-1")==1 && c.peers==0);
        c.reject(oldPeer,"PEER_NOT_FOUND");
        check(c.count("connect/call/-1")==0 && c.m.dial==null);
        c.stop(false);
        h.stop(false);
    }
    public static void main(String[] args) {
        revisionAndStop();
        System.out.println("PASS in-place revision, obsolete listener, Stop, new expected code, stale peer rejected");
        var none = exercise(Mode.NONE,false);
        check(none.equals(exercise(Mode.OLD,false)));
        check(none.equals(exercise(Mode.NONE,true)));
        exercise(Mode.MISMATCH,false);
        exercise(Mode.LIVE,false);
        System.out.println("PASS baseline, disabled, BUSY/retry/absent, same phase, complementary roles both ways");
        System.out.println("PASS identical normalized native traces: none vs obsolete TXT, none vs query-clear exception");
        System.out.println("PASS current different TXT excluded, matching TXT alone => filtered=1, consented connect, client in both directions");
    }
}
