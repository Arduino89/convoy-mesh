package com.example.convoy_mesh;

import android.content.Context;
import android.net.wifi.p2p.*;
import android.net.wifi.p2p.nsd.WifiP2pServiceRequest;
import android.os.Handler;
import io.flutter.plugin.common.*;
import java.io.*;
import java.nio.file.*;
import java.util.*;

// Real adapter + StandardMethodCodec. Change only when the simulated
// callbacks arrive. All values in this fixture are synthetic.
public final class LateProbe implements EventChannel.EventSink {
    static final class Radio extends WifiP2pManager {
        String hold;
        ActionListener action;
        GroupInfoListener check;
        public void discoverServices(Channel c, ActionListener a) {
            if ("query".equals(hold)) { trace.add("discover"); action=a; }
            else super.discoverServices(c,a);
        }
        public void addServiceRequest(Channel c, WifiP2pServiceRequest r, ActionListener a) {
            if ("add_request".equals(hold)) { trace.add("addRequest"); action=a; }
            else super.addServiceRequest(c,r,a);
        }
        public void removeGroup(Channel c, ActionListener a) {
            if ("removeGroup".equals(hold)) { trace.add("remove"); action=a; }
            else super.removeGroup(c,a);
        }
        public void requestGroupInfo(Channel c, GroupInfoListener l) {
            if ("cleanupCheck".equals(hold) && check==null) { trace.add("count"); check=l; }
            else super.requestGroupInfo(c,l);
        }
    }
    final Radio m=new Radio();
    final Context ctx=new Context() {
        public Object getSystemService(String service) {
            return "wifip2p".equals(service) ? m : super.getSystemService(service);
        }
    };
    final ConvoyWifiDirectLabAdapter adapter=new ConvoyWifiDirectLabAdapter(ctx,()->false);
    final StandardMethodCodec codec=StandardMethodCodec.INSTANCE;
    final List<String> operations=new ArrayList<>(), events=new ArrayList<>();
    final List<byte[]> envelopes=new ArrayList<>();
    String id="bench-origin", peer;
    boolean enabled=true;
    LateProbe() { adapter.onListen(null,this); }
    static void require(boolean ok,Object msg) { if (!ok) throw new AssertionError(msg); }
    public void error(String c,String msg,Object details) { throw new AssertionError(c); }
    public void endOfStream() { throw new AssertionError(); }
    public void success(Object raw) {
        var b=codec.encodeSuccessEnvelope(raw).flip();
        var e=(Map<?,?>)codec.decodeEnvelope(b.duplicate());
        var type=e.get("type");
        if (!"p9_observation".equals(type)) {
            operations.add("event/"+type);
            if ("peers_updated".equals(type) && (Integer)e.get("peer_count")==1)
                peer=(String)((Map<?,?>)((List<?>)e.get("peers")).get(0)).get("peer_id");
            return;
        }
        require(e.keySet().equals(Set.of("type","session_id","stage","outcome","value",
                "call","native_ms","duration_ms")),"unexpected field");
        require((Long)e.get("duration_ms")>=0 && (Long)e.get("native_ms")>=0,"clock");
        events.add(e.get("session_id")+"/"+e.get("stage")+"/"+e.get("call")+"/"+
                e.get("outcome")+"/"+e.get("value"));
        byte[] bytes=new byte[b.remaining()];
        b.get(bytes);
        envelopes.add(bytes);
    }
    void call(String method) {
        var args=method.equals("connectPeer") ?
            Map.of("sessionId",id,"peerId",peer,"userConsented",true) :
            Map.of("sessionId",id,"hostCode","inv-42","observe",enabled);
        var call=codec.decodeMethodCall(codec.encodeMethodCall(new MethodCall(method,args)).flip());
        adapter.onMethodCall(call,new MethodChannel.Result() {
            public void success(Object value) { operations.add(method+"/ok"); }
            public void error(String code,String msg,Object details) { operations.add(method+"/"+code); }
            public void notImplemented() { throw new AssertionError(method); }
        });
    }
    List<String> at(String stage) {
        return events.stream().filter(s->s.contains("/"+stage+"/")).toList();
    }
    void deadline(String stage) {
        m.hold=stage;
        m.holdAd=stage.equals("advertisement");
        call("startSharedOutingRadio");
        if (m.holdAd || stage.equals("createGroup")) call("createOwnerGroup");
        else call("discoverPeers");
        if (stage.equals("removeGroup") || stage.equals("cleanupCheck")) call("stopAll");
        if (m.holdAd) m.action=m.advertise;
        if (stage.equals("createGroup")) m.action=m.create;
        Handler.advance((stage.equals("cleanupCheck") ? 350 : 1500)-1);
        if (enabled) require(at(stage).size()==1,events);
        Handler.advance(1);
        if (enabled) require(at(stage).size()==2 &&
                at(stage).get(1).endsWith("/timed_out/-1"),events);
    }
    void deliver(int variant) {
        if (variant!=0) {
            if (m.check!=null) m.check.onGroupInfoAvailable(variant==1 ? null : new WifiP2pGroup());
            else if (variant==1) m.action.onSuccess();
            else m.action.onFailure(2); // A late BUSY must not cause another attempt.
        }
        Handler.advance(5500);
        require(m.dial==null && !operations.contains("event/group_formed"),operations);
    }
    String effect() { return operations+" "+m.trace+" "+m.snapshots+" "+m.queries; }
    void save(Path path) throws Exception {
        try(var out=new DataOutputStream(Files.newOutputStream(path))) {
            for(byte[] b:envelopes) { out.writeInt(b.length); out.write(b); }
        }
    }
    static boolean compare(String stage,Path dir) throws Exception {
        var missing=new LateProbe();
        missing.deadline(stage);
        var prefix=List.copyOf(missing.events);
        missing.deliver(0);
        var base=prefix.stream().filter(s->s.contains("/"+stage+"/")).toList();
        require(base.size()==2,base);
        String key=base.get(0).split("/call/")[0]+"/";
        require(base.get(1).equals(key+"timed_out/-1"),base);
        boolean good=true;
        for(int variant=1;variant<=2;variant++) {
            var p=new LateProbe();
            p.deadline(stage);
            require(prefix.equals(p.events),p.events);
            p.deliver(variant);
            require(p.effect().equals(missing.effect()),p.effect());
            String result=stage.equals("cleanupCheck") ?
                (variant==1?"absent/-1":"present/-1") : (variant==1?"accepted/-1":"rejected/2");
            var expected=List.of(base.get(0),base.get(1),key+"late/-1",key+result);
            good &= expected.equals(p.at(stage).stream().filter(s->s.startsWith(key)).toList());
            require(p.events.stream().filter(s->!s.startsWith(key)).toList().equals(
                missing.events.stream().filter(s->!s.startsWith(key)).toList()),"other calls changed");
            if (stage.equals("query") && variant==2) p.save(dir.resolve("query.bin"));
            if (stage.equals("cleanupCheck") && variant==1) p.save(dir.resolve("cleanup.bin"));
            var snapshot=List.copyOf(p.events);
            p.deliver(variant);
            require(snapshot.equals(p.events) && p.effect().equals(missing.effect()),"duplicate callback");
        }
        var silent=new LateProbe();
        silent.enabled=false;
        silent.deadline(stage);
        silent.deliver(2);
        require(silent.events.isEmpty() && silent.effect().equals(missing.effect()),"consent");
        System.out.println(stage+" samePrefix=true sameRadio=true late="+good+" silent=true "+missing.effect());
        return good;
    }
    static void staleConnect() {
        var p=new LateProbe();
        p.call("startSharedOutingRadio"); p.call("discoverPeers");
        p.m.devices.devices.add(p.m.device);
        p.m.txt("inv-42");
        require(p.peer!=null,"missing peer");
        p.call("connectPeer");
        Handler.advance(5001);
        p.call("stopAll");
        p.id="bench-next";
        p.call("startSharedOutingRadio");
        var before=p.effect();
        p.m.dial.onFailure(2);
        require(p.effect().equals(before),"stale side effect");
        var rows=p.at("connect");
        require(rows.size()==4 && rows.get(2).endsWith("/late/-1") &&
            rows.get(3).endsWith("/rejected/2") &&
            rows.stream().allMatch(s->s.startsWith("bench-origin/")),rows);
        p.call("stopAll");
        System.out.println("invalidated connect old handle only, no operational effect");
    }
    public static void main(String[] args) throws Exception {
        boolean ok=true;
        for (String stage: List.of("query","add_request","advertisement","createGroup","removeGroup","cleanupCheck"))
            ok &= compare(stage,Path.of(args[0]));
        require(ok,"deadline masked an actual callback");
        staleConnect();
    }
}
