package com.example.convoy_mesh;

import android.content.Context;
import android.hardware.SensorEvent;
import android.os.SystemClock;
import android.view.Display;
import io.flutter.plugin.common.*;
import java.util.*;
import java.nio.ByteBuffer;

// Flutter codec, MethodChannel and OutdoorCompass run unmodified.
public final class CompassProbe extends Context implements BinaryMessenger {
    static final StandardMethodCodec codec = StandardMethodCodec.INSTANCE;
    static final String name = "convoy_mesh/map_compass";
    static void check(boolean ok){ if (!ok) throw new AssertionError(); }
    BinaryMessageHandler input;
    List<Map<?,?>> events = new ArrayList<>();
    public void setMessageHandler(String n, BinaryMessageHandler h){check(name.equals(n));input=h;}
    public void send(String n,ByteBuffer msg){send(n,msg,null);}
    public void send(String n,ByteBuffer msg,BinaryReply reply){
        check(name.equals(n));
        MethodCall call=codec.decodeMethodCall(msg.flip());
        check(call.method.equals("heading"));
        Map<?,?> e=(Map<?,?>)call.arguments;
        check(e.keySet().equals(Set.of("id","state","degrees")));
        events.add(e);
    }
    void call(String method, int token, Object expected){
        var replies=new ArrayList<>();
        var buffer=codec.encodeMethodCall(new MethodCall(method,token));
        input.onMessage(buffer.flip(), data -> replies.add(codec.decodeEnvelope(data.flip())));
        check(replies.size()==1 && Objects.equals(replies.get(0),expected));
    }
    void last(int id,String state,Double angle){
        var e=events.get(events.size()-1);
        check(e.get("id").equals(id) && state.equals(e.get("state")) && Objects.equals(angle,e.get("degrees")));
    }
    void tick(int count){
        for(int i=0;i<count;i++){
            var e=new SensorEvent();
            SystemClock.now+=100;
            e.timestamp=SystemClock.now*1000000;
            sensors.active.onSensorChanged(e);
        }
    }
    void run(){
        var device=new OutdoorCompass(this,this);
        var screen=new Display();
        call("start",1,false);
        device.resume(screen);
        call("start",0,false);
        sensors.available=15; // game vector alone is not north-referenced
        call("start",2,false);
        sensors.available=11;
        sensors.denied=true;
        call("start",3,false);
        sensors.denied=false;
        sensors.refused=true;
        call("start",4,false);
        sensors.refused=false;
        check(sensors.active==null && events.isEmpty());
        call("start",5,true);
        tick(3);last(5,"waiting",null);
        tick(1);last(5,"ready",0.0);
        screen.rotation=1;
        tick(1);last(5,"waiting",null);
        tick(3);last(5,"ready",90.0);
        sensors.active.onAccuracyChanged(null,0);
        last(5,"calibrate",null);
        var broken=new SensorEvent();
        broken.values=new float[5];
        SystemClock.now+=120;
        sensors.active.onSensorChanged(broken);
        last(5,"unreliable",null);
        var old=sensors.active;
        var count=events.size();
        device.pause();
        call("start",6,false);
        check(sensors.active==null);
        device.resume(screen);
        check(sensors.active==null);
        sensors.available=20;
        call("start",7,true);
        call("stop",5,null);
        old.onSensorChanged(new SensorEvent());
        old.onAccuracyChanged(null,0);
        check(events.size()==count);
        tick(4);last(7,"ready",90.0);
        call("start",8,true);
        call("stop",7,null);
        tick(4);last(8,"ready",90.0);
        call("stop",8,null);
        device.pause();
        check(sensors.active==null && sensors.registered==3 && sensors.unregistered==3);
        System.out.println("PASS missing/game, denied, refused, rotation, calibration, invalid vector, pause, late callback, restart, stop. Registers=3 unregisters=3");
    }
    public static void main(String[] args){new CompassProbe().run();}
}
