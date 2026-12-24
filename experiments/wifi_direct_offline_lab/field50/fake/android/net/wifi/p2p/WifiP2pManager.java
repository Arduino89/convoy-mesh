package android.net.wifi.p2p;
import java.util.*;import android.content.*; import android.net.wifi.p2p.nsd.*;
public class WifiP2pManager  {

public static class Channel { public void close(){} }
public interface ChannelListener { void onChannelDisconnected(); }
public interface ActionListener { void onSuccess(); void onFailure(int n); }
public interface PeerListListener { void onPeersAvailable(WifiP2pDeviceList l); }
public interface GroupInfoListener { void onGroupInfoAvailable(WifiP2pGroup g); }
public interface ConnectionInfoListener { void onConnectionInfoAvailable(WifiP2pInfo i); }
public interface DnsSdServiceResponseListener { void onDnsSdServiceAvailable(String a,String b,WifiP2pDevice d); }
public interface DnsSdTxtRecordListener { void onDnsSdTxtRecordAvailable(String a, Map<String,String> b,WifiP2pDevice d); }
public List<String> trace=new ArrayList<>();
public DnsSdTxtRecordListener txt;
public WifiP2pDnsSdServiceInfo ad;public ActionListener dial,create,advertise;
public ChannelListener lost;
public WifiP2pDevice device=new WifiP2pDevice();
public WifiP2pDeviceList devices=new WifiP2pDeviceList();
public WifiP2pInfo state=new WifiP2pInfo();
public WifiP2pConfig last;
public ConnectionInfoListener pending;
public boolean missingCount=false,holdInfo=false,blockRemoval=false,holdAd=false;
public boolean rejectPublic, rejectRetire, throwPublic;
public int failures;
public boolean published(){return ad!=null && ad.txt.getOrDefault("room","").startsWith("inv-");}
public int snapshots=0,queries=0;
public Channel initialize(Context c,android.os.Looper l,ChannelListener cl){lost=cl;return new Channel();}
public void requestConnectionInfo(Channel c,ConnectionInfoListener i){queries++;if(holdInfo)pending=i;else i.onConnectionInfoAvailable(state);}
public void requestGroupInfo(Channel c,GroupInfoListener l){trace.add("count");if(!missingCount)l.onGroupInfoAvailable(state.groupFormed?new WifiP2pGroup():null);}
public void requestPeers(Channel c,PeerListListener l){snapshots++;l.onPeersAvailable(devices);}
public void setDnsSdResponseListeners(Channel c,DnsSdServiceResponseListener s,DnsSdTxtRecordListener t){txt=t;}
public void addServiceRequest(Channel c,WifiP2pServiceRequest r,ActionListener a){trace.add("addRequest");a.onSuccess();}
public void discoverServices(Channel c,ActionListener a){trace.add("discover");a.onSuccess();}
public void addLocalService(Channel c,WifiP2pServiceInfo i,ActionListener a){
 trace.add("ad");
 var next=(WifiP2pDnsSdServiceInfo)i;
 if(rejectPublic && next.txt.getOrDefault("room","").startsWith("inv-")){
  rejectPublic=false;failures++;a.onFailure(0);return;
 }
 ad=next;advertise=a;
 if(throwPublic && published()){throwPublic=false;failures++;throw new IllegalStateException();}
 if(!holdAd)a.onSuccess();
}
public void removeLocalService(Channel c,WifiP2pServiceInfo i,ActionListener a){
 trace.add("unad");
 if(rejectRetire && published()){rejectRetire=false;failures++;a.onFailure(0);return;}
 ad=null;a.onSuccess();
}
public void createGroup(Channel c,ActionListener a){trace.add("create");create=a;}
public void connect(Channel c,WifiP2pConfig config,ActionListener a){trace.add("connect");last=config;dial=a;}
public void stopPeerDiscovery(Channel c,ActionListener a){trace.add("stopDiscovery");}
public void cancelConnect(Channel c,ActionListener a){trace.add("cancel");}
public void clearLocalServices(Channel c,ActionListener a){trace.add("clearLocal");ad=null;}
public void clearServiceRequests(Channel c,ActionListener a){trace.add("clearReq");}
public void removeGroup(Channel c,ActionListener a){trace.add("remove");if(blockRemoval)a.onFailure(2);else{state.groupFormed=false;a.onSuccess();}}
public void txt(String v){txt.onDnsSdTxtRecordAvailable("convoy-lab._convoy-outing._tcp.local.", Map.of("room",v),device);}

}
