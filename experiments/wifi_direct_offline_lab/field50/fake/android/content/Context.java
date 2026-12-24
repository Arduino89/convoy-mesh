package android.content;

public class Context  {

public int bankSlot;
public boolean permission=true;
public BroadcastReceiver receiver;
public final android.net.wifi.p2p.WifiP2pManager radio=new android.net.wifi.p2p.WifiP2pManager();
public final android.net.wifi.WifiManager wifi=new android.net.wifi.WifiManager();
public final android.location.LocationManager location=new android.location.LocationManager();
public final android.content.pm.PackageManager pm=new android.content.pm.PackageManager();
public Context getApplicationContext(){return this;}
public Object getSystemService(String key){return switch(key){case "bluetooth" -> new android.bluetooth.BluetoothManager();case "wifi" -> wifi;case "wifip2p" -> radio;case "location" -> location;default -> null;};}
public android.content.pm.PackageManager getPackageManager(){return pm;}
public String getPackageName(){return "test";}
public Intent registerReceiver(BroadcastReceiver r,IntentFilter f,int flags){receiver=r;return null;}
public Intent registerReceiver(BroadcastReceiver r,IntentFilter f){receiver=r;return null;}
public void unregisterReceiver(BroadcastReceiver r){receiver=null;}
public void info(){receiver.onReceive(this,new Intent("android.net.wifi.p2p.CONNECTION_STATE_CHANGE"));}

}
