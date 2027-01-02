#!/usr/bin/env bash
# Host doubles only, linked to the SDK-compiled Android code from a/native.sh.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
main=${1:?pass the main directory from a/native.sh}
out=$(mktemp -d "${TMPDIR:-/tmp}/heading.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
mkdir -p "$out"/android/{os,content,hardware,view}
cat > "$out/android/content/Context.java" <<'JAVA'
package android.content;
public class Context {
    public final android.hardware.SensorManager sensors = new android.hardware.SensorManager();
    public <T> T getSystemService(Class<T> cls){return cls.cast(sensors);}
}
JAVA
cat > "$out/android/os/SystemClock.java" <<'JAVA'
package android.os;
public class SystemClock {
    public static long now = 5000;
    public static long elapsedRealtime(){return now;}
}
JAVA
cat > "$out/android/view/Display.java" <<'JAVA'
package android.view;
public class Display {
    public int rotation;
    public int getRotation(){return rotation;}
}
JAVA
cat > "$out/android/hardware/Sensor.java" <<'JAVA'
package android.hardware;
public class Sensor {}
JAVA
cat > "$out/android/hardware/SensorEvent.java" <<'JAVA'
package android.hardware;
public class SensorEvent {
    public long timestamp;
    public float[] values = {0,0,0,1,0.12f};
    public int accuracy = 3;
}
JAVA
cat > "$out/android/hardware/SensorEventListener.java" <<'JAVA'
package android.hardware;
public interface SensorEventListener {
    void onSensorChanged(SensorEvent event);
    void onAccuracyChanged(Sensor sensor, int accuracy);
}
JAVA
cat > "$out/android/hardware/SensorManager.java" <<'JAVA'
package android.hardware;
public class SensorManager {
    public int available=11, registered, unregistered;
    public boolean denied, refused;
    public SensorEventListener active;
    public Sensor getDefaultSensor(int type){
        if(type!=11 && type!=20) throw new AssertionError("unapproved sensor "+type);
        return type==available ? new Sensor() : null;
    }
    public boolean registerListener(SensorEventListener l,Sensor sensor,int period){
        if(active!=null || period<100000 || sensor==null) throw new AssertionError();
        if(denied) throw new SecurityException();
        if(refused) return false;
        registered++;
        active=l;
        return true;
    }
    public void unregisterListener(SensorEventListener l){
        if(active==null)return;
        if(l!=active)throw new AssertionError();
        active=null;
        unregistered++;
    }
    public static void getRotationMatrixFromVector(float[] a,float[] v){
        // Only a known horizontal, north-facing fixture. ScreenHeading has
        // independent tests with synthetic nontrivial ENU matrices.
        if(v[3]!=1) throw new AssertionError();
        a[0]=a[4]=a[8]=1;
    }
}
JAVA
cp="$main:$KIT/kotlinc/lib/kotlin-stdlib.jar:$FLUTTER_ROOT/bin/cache/artifacts/engine/android-x64/flutter.jar"
javac -cp "$cp" -d "$out" "$out"/android/*/*.java "$here/CompassProbe.java"
java -cp "$out:$cp" com.example.convoy_mesh.CompassProbe
