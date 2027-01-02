package com.example.convoy_mesh;

import android.content.Context;
import io.flutter.plugin.common.*;
import java.util.*;
import java.util.concurrent.*;
import java.lang.reflect.*;

// Same production methods, Network.getAllByName counts and always fails.
// No service traffic, no coordinates. Reject socket creation as a second fence.
public class NetworkProbe extends Context {
    boolean visible=true;
    int requests=0;
    final OutdoorBasemap map = new OutdoorBasemap(this, () -> visible);
    static void check(boolean ok){if(!ok)throw new AssertionError();}
    String open(int id) throws Exception {
        Method method=OutdoorBasemap.class.getDeclaredMethod("open",Integer.class);
        method.setAccessible(true);
        return (String)method.invoke(map,id);
    }
    void tile(int id, int zoom) throws Exception {
        requests++;
        var reply=new CompletableFuture<Object>();
        Method method=OutdoorBasemap.class.getDeclaredMethod("load",MethodCall.class,MethodChannel.Result.class);
        method.setAccessible(true);
        method.invoke(map, new MethodCall("tile",Map.of("lease",id,"z",zoom,"x",3,"y",5)),
            new MethodChannel.Result() {
                public void success(Object data){reply.complete(data);}
                public void error(String c,String m,Object d){throw new AssertionError();}
                public void notImplemented(){throw new AssertionError();}
            });
        check(reply.get(3,TimeUnit.SECONDS)==null);
    }
    void run() throws Exception {
        cm.local.caps.validated=false;
        cm.cellular.caps.mobile=true;
        cm.cellular.caps.validated=false;
        tile(1,4); check(open(1)==null); tile(1,4);
        cm.cellular.caps.validated=true;
        visible=false; check(open(2)==null); tile(2,4);
        visible=true; check("mobile".equals(open(3)));
        tile(2,4); tile(3,22);
        check(cm.local.lookups==0 && cm.cellular.lookups==0);
        tile(3,4);
        check(cm.local.lookups==0 && cm.cellular.lookups==1);
        visible=false; tile(3,4);
        visible=true; cm.cellular.caps.validated=false; tile(3,4);
        cm.watcher.onLost(cm.cellular);
        cm.cellular.caps.validated=true; tile(3,4);
        check(cm.watcher==null && cm.cellular.lookups==1);
        cm.local.caps.validated=true;
        check("wifi".equals(open(4))); tile(3,4); tile(4,4);
        map.close(); tile(4,4);
        check(cm.watcher==null && cm.local.lookups==1 && cm.cellular.lookups==1);
        check(requests==12);
        System.out.println("PASS requested="+requests+", synthetic DNS=2 (1 mobile, 1 Wi-Fi), sockets=0");
    }
    public static void main(String[] args) {
        try { new NetworkProbe().run(); System.exit(0); }
        catch(Throwable e){e.printStackTrace(); System.exit(1);}
    }
}
