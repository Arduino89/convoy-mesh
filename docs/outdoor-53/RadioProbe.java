package com.example.convoy_mesh;

import android.content.Context;
import android.os.Handler;
import io.flutter.plugin.common.*;
import java.util.*;
import java.nio.ByteBuffer;

// Same Android doubles as field50. Exercise the real adapter through the
// Flutter codec. Do not retain decoded peer records or print channel data.
public final class RadioProbe implements EventChannel.EventSink {
    final Context phone = new Context();
    final ConvoyWifiDirectLabAdapter adapter = new ConvoyWifiDirectLabAdapter(phone, () -> false);
    final StandardMethodCodec codec = StandardMethodCodec.INSTANCE;
    final List<String> observations = new ArrayList<>();
    int peers = -1;
    String id, peer;
    RadioProbe() { adapter.onListen(null, this); }
    static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    public void endOfStream() { throw new AssertionError(); }
    public void error(String code,String message,Object details) { throw new AssertionError(); }
    public void success(Object data) {
        var encoded = codec.encodeSuccessEnvelope(data);
        var e = (Map<?,?>)codec.decodeEnvelope(encoded.flip());
        if ("peers_updated".equals(e.get("type"))) {
            peers = (Integer)e.get("peer_count");
            if (peers==1) peer = (String)((Map<?,?>)((List<?>)e.get("peers")).get(0)).get("peer_id");
        }
        if (!"p9_observation".equals(e.get("type"))) return;
        check(e.keySet().equals(Set.of("type","stage","outcome","session_id","call",
                                       "value","duration_ms","native_ms")));
        check(id.equals(e.get("session_id")));
        observations.add(e.get("stage")+"/"+e.get("outcome")+"/"+e.get("value"));
    }
    void call(String method) {
        var args = method.equals("connectPeer") ?
                Map.of("sessionId",id,"peerId",peer,"userConsented",true) :
                Map.of("sessionId",id,"hostCode","inv-42","observe",!id.equals("legacy"));
        ByteBuffer bytes=codec.encodeMethodCall(new MethodCall(method,args));
        adapter.onMethodCall(codec.decodeMethodCall(bytes.flip()),new MethodChannel.Result() {
            public void success(Object value) { }
            public void notImplemented() { throw new AssertionError(); }
            public void error(String code,String message,Object details) {
                check(code.equals("P2P_CREATE_GROUP_FAILED") && id.equals("missing"));
            }
        });
    }
    void start(String session) {
        id=session;
        call("startSharedOutingRadio");
    }
    void expect(String row) {
        if (!observations.contains(row)) throw new AssertionError("Missing "+row);
    }
    void run() {
        var m=phone.radio;
        start("legacy");
        call("discoverPeers");
        call("stopAll");
        check(observations.isEmpty());

        start("search");
        call("discoverPeers");
        expect("query/accepted/-1");
        expect("requestPeers/received/0");
        check(peers==0 && m.dial==null);
        phone.radio.holdInfo=true;
        phone.info();
        Handler.advance(5001);
        expect("connectionInfo/timed_out/-1");
        m.pending.onConnectionInfoAvailable(m.state);
        expect("connectionInfo/late/-1");
        expect("connectionInfo/absent/-1");
        phone.radio.holdInfo=false;

        var owner=new RadioProbe();
        owner.start("create");
        owner.call("createOwnerGroup");
        var radio=owner.phone.radio;
        radio.create.onSuccess();
        owner.expect("advertisement/accepted/-1");
        owner.expect("createGroup/accepted/-1");
        radio.state.isGroupOwner=radio.state.groupFormed=true;
        owner.phone.info();
        owner.expect("connectionInfo/owner/-1");
        check(m.dial==null && peers==0);
        m.devices.devices.add(m.device);
        m.txt.onDnsSdTxtRecordAvailable(radio.ad.domain,Map.of("room","inv-24"),m.device);
        expect("dnsTxt/different/-1");
        expect("requestPeers/received/1");
        expect("requestPeers/filtered/0");
        check(Collections.frequency(observations,"requestPeers/filtered/0")>=2);
        check(peers==0);
        m.txt.onDnsSdTxtRecordAvailable(radio.ad.domain,radio.ad.txt,m.device);
        expect("dnsTxt/match/-1");
        expect("requestPeers/filtered/1");
        check(peers==1 && peer!=null && m.dial==null);
        call("connectPeer");
        expect("connect/call/-1");
        Handler.advance(5001);
        expect("connect/timed_out/-1");
        m.state.isGroupOwner=true;
        m.state.groupFormed=true;
        m.dial.onSuccess();
        expect("connect/late/-1");
        expect("connect/accepted/-1");
        expect("connectionInfo/wrongRole/-1");
        m.state.isGroupOwner=false;
        phone.info();
        expect("connectionInfo/client/-1");
        call("stopAll");
        owner.call("stopAll");
        expect("removeGroup/accepted/-1");
        expect("cleanupCheck/absent/-1");

        // Reverse roles on the same adapter. Existing Android timeout,
        // never force a callback to make the failed attempt succeed.
        start("missing");
        call("createOwnerGroup");
        Handler.advance(1501);
        expect("createGroup/timed_out/-1");
        call("stopAll");
        start("again");
        call("createOwnerGroup");
        m.create.onSuccess();
        expect("createGroup/accepted/-1");
        m.blockRemoval=true;
        call("stopAll");
        expect("removeGroup/rejected/2");
        expect("removeGroup/busyRetry/-1");
        m.blockRemoval=false;
        Handler.advance(351);
        check(Collections.frequency(observations,"removeGroup/accepted/-1")>=2);
        System.out.println("PASS codec, consent, no peers, late info, filter, match, late connect, wrong role, client, release, busy, role swap, timeout, retry");
    }
    public static void main(String[] args) { new RadioProbe().run(); }
}
