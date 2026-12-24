package android.net.wifi.p2p.nsd;

public class WifiP2pDnsSdServiceInfo extends WifiP2pServiceInfo {
public String domain;public java.util.Map<String,String> txt;public static WifiP2pDnsSdServiceInfo newInstance(String instance,String service,java.util.Map<String,String> txt){var ad=new WifiP2pDnsSdServiceInfo();ad.domain=instance+"."+service+".local.";ad.txt=txt;return ad;}
}
