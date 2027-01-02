#!/usr/bin/env bash
# Compile only test doubles. Use the actual SDK-compiled production classes.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
out=$(mktemp -d "${TMPDIR:-/tmp}/tile.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
cd0=$PWD
main=${1:?pass the main directory from a/native.sh}
mkdir -p "$out/android/net" "$out/android/content"
cat > "$out/android/net/NetworkCapabilities.java" <<'JAVA'
package android.net;
public final class NetworkCapabilities {
    public boolean validated=true, mobile, captive, vpn;
    public boolean hasCapability(int cap) {
        return switch(cap){ case 12,21 -> true; case 16 -> validated; case 17 -> captive; default -> false; };
    }
    public boolean hasTransport(int type) {
        return switch(type){ case 0 -> mobile; case 1 -> !mobile; case 4 -> vpn; default -> false; };
    }
}
JAVA
cat > "$out/android/net/Network.java" <<'JAVA'
package android.net;
import java.net.*;
import javax.net.SocketFactory;
public class Network {
    public final NetworkCapabilities caps=new NetworkCapabilities();
    public volatile int lookups=0;
    public SocketFactory getSocketFactory() {
        return new SocketFactory() {
            public Socket createSocket(){throw new AssertionError();}
            public Socket createSocket(String h,int p){throw new AssertionError();}
            public Socket createSocket(String h,int p,InetAddress a,int b){throw new AssertionError();}
            public Socket createSocket(InetAddress h,int p){throw new AssertionError();}
            public Socket createSocket(InetAddress h,int p,InetAddress a,int b){throw new AssertionError();}
        };
    }
    public InetAddress[] getAllByName(String name) throws UnknownHostException {
        if (!"tile.openstreetmap.org".equals(name)) throw new AssertionError();
        lookups++;
        throw new UnknownHostException("synthetic stop before network");
    }
}
JAVA
cat > "$out/android/net/NetworkRequest.java" <<'JAVA'
package android.net;
public class NetworkRequest {
    public static class Builder {
        public Builder addCapability(int c){return this;}
        public Builder removeCapability(int c){return this;}
        public NetworkRequest build(){return new NetworkRequest();}
    }
}
JAVA
cat > "$out/android/net/ConnectivityManager.java" <<'JAVA'
package android.net;
public class ConnectivityManager {
    public final Network local=new Network(), cellular=new Network();
    public NetworkCallback watcher;
    public Network getActiveNetwork(){return local;}
    public Network[] getAllNetworks(){return new Network[]{local,cellular};}
    public NetworkCapabilities getNetworkCapabilities(Network n){return n.caps;}
    public void registerNetworkCallback(NetworkRequest r, NetworkCallback c){watcher=c;}
    public void unregisterNetworkCallback(NetworkCallback c){if(watcher!=c)throw new AssertionError();watcher=null;}
    public static class NetworkCallback {
        public void onLost(Network n){}
        public void onBlockedStatusChanged(Network n, boolean b){}
        public void onCapabilitiesChanged(Network n, NetworkCapabilities c){}
    }
}
JAVA
cat > "$out/android/content/Context.java" <<'JAVA'
package android.content;
public class Context {
    public final android.net.ConnectivityManager cm = new android.net.ConnectivityManager();
    public <T> T getSystemService(Class<T> cls){return cls.cast(cm);}
    public java.io.File getCacheDir(){return new java.io.File(System.getProperty("java.io.tmpdir"));}
}
JAVA
cp="$main:$KIT/kotlinc/lib/kotlin-stdlib.jar:$FLUTTER_ROOT/bin/cache/artifacts/engine/android-x64/flutter.jar:$NATIVE/okhttp-4.12.0.jar:$NATIVE/okio-jvm-3.6.0.jar"
javac -cp "$cp" -d "$out" "$out"/android/{net,content}/*.java \
  "$cd0"/experiments/wifi_direct_offline_lab/field50/fake/android/os/{Build,Handler,Looper}.java \
  "$here/NetworkProbe.java"
timeout 20 java -Djava.io.tmpdir="$out" -cp "$out:$cp" com.example.convoy_mesh.NetworkProbe
