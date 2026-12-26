package com.example.convoy_mesh;
import android.content.Context;
import android.net.wifi.p2p.*;
import io.flutter.plugin.common.*;
import java.util.*;
import java.nio.*;
import java.io.*;
import java.lang.reflect.Proxy;
class TcpRig implements EventChannel.EventSink {
 static final StandardMethodCodec codec=StandardMethodCodec.INSTANCE;
 static final Map<Integer,TcpRig> all=new HashMap<>();
 final int slot;
 static java.net.InetAddress address(int slot) {
   int net=Integer.parseInt(System.getenv().getOrDefault("BANK_NET","50"));
   if(net<1||net>254)throw new IllegalArgumentException();
   try { return java.net.InetAddress.getByAddress(new byte[]{127,0,(byte)net,(byte)(11+slot)}); }
   catch (java.net.UnknownHostException ex){throw new AssertionError(ex);}
 }
 int mode;
 boolean busy, away, missAd;
 int missed;
 final Context c=new Context();
 final WifiP2pManager m=c.radio;
 final ConvoyWifiDirectLabAdapter a=new ConvoyWifiDirectLabAdapter(c,()->false);
 final SharedOutingBridge ledger;
 BinaryMessenger.BinaryMessageHandler messenger;
 static void send(String id, ByteBuffer out){
  out.flip();byte[] val=new byte[out.remaining()];out.get(val);
  System.out.println(id+" "+Base64.getEncoder().encodeToString(val));
 }
 TcpRig(int i){
  slot=i;c.bankSlot=i;ledger=new SharedOutingBridge(c,()->true);a.onListen(null,this);
  ledger.register((BinaryMessenger)Proxy.newProxyInstance(getClass().getClassLoader(),new Class[]{BinaryMessenger.class},(p,method,args)->{
   if(method.getName().equals("setMessageHandler"))messenger=(BinaryMessenger.BinaryMessageHandler)args[1];
   return null;
  }));
 }
 public void success(Object data){send("e"+slot,codec.encodeSuccessEnvelope(data));}
 public void error(String code,String msg,Object details){throw new AssertionError();}
 public void endOfStream(){throw new AssertionError();}
 void deliver(TcpRig owner){
  if(away || owner.away || owner==this||owner.m.ad==null || !owner.m.state.groupFormed || m.txt==null || c.receiver==null || m.state.groupFormed)return;
  if((mode&256)!=0 && owner.slot==0) return;
  // Lose one whole opportunity. No callback, even when TXT would repeat.
  if(missAd){missAd=false;missed++;return;}
  var ad=owner.m.ad; m.state.groupOwnerAddress=address(owner.slot);
  if("1".equals(System.getenv("FIELD_SQL")))
   send("m"+owner.slot,codec.encodeSuccessEnvelope(true));
  if((mode&512)!=0){
   // Matching TXT callbacks precede Android's peer list. Defer only
   // notification of the populated list, not the radio or TCP result.
   m.devices.devices.clear();
   for(int i=0;i<2;i++)m.txt.onDnsSdTxtRecordAvailable(ad.domain,ad.txt,m.device);
   m.devices.devices.add(m.device);
   m.txt.onDnsSdTxtRecordAvailable(ad.domain,ad.txt,m.device);
   return;
  }
  if((mode&1)!=0){m.devices.devices.clear();m.txt.onDnsSdTxtRecordAvailable(ad.domain,ad.txt,m.device);}
  m.devices.devices.clear();m.devices.devices.add(m.device);
  m.txt.onDnsSdTxtRecordAvailable(ad.domain,ad.txt,m.device);
  if((mode&2)!=0)m.txt.onDnsSdTxtRecordAvailable(ad.domain,ad.txt,m.device);
 }
 void act(String id,String channel,ByteBuffer bytes){
  if(channel.equals("p9")){messenger.onMessage(bytes,b->send(id,b));return;}
  MethodCall call=codec.decodeMethodCall(bytes);
  if(channel.equals("fixture")){
   if(call.method.equals("mode")){mode=(Integer)call.arguments;busy=false;}
   if(call.method.equals("away")){
    away=(Integer)call.arguments!=0;
    if(!away)for(var p:all.values()){deliver(p);p.deliver(this);}
   }
   if(call.method.equals("missAd")) missAd=true;
   if(call.method.equals("peersReady"))
    c.receiver.onReceive(c,new android.content.Intent("android.net.wifi.p2p.PEERS_CHANGED"));
   if(call.method.equals("loss")){m.state.groupFormed=false;c.info();}
   if(call.method.equals("advertising")){
    // Compare in the harness, never print the discovery value.
    String hint=call.argument("hint");
    boolean scoped=m.ad!=null && hint!=null && hint.equals(m.ad.txt.get("room"));
    send(id,codec.encodeSuccessEnvelope(Map.of("private",scoped,"public",m.published(),
      "formed",m.state.groupFormed,"missed",missed,"failures",m.failures,"cleanup",Collections.frequency(m.trace,"clearLocal"))));
    return;
   }
   if(call.method.equals("rejectAdd"))m.rejectPublic=true;
   if(call.method.equals("rejectRetire"))m.rejectRetire=true;
   if(call.method.equals("holdAd"))m.holdAd=true;
   if(call.method.equals("throwAd"))m.throwPublic=true;
   send(id,codec.encodeSuccessEnvelope(true));return;
  }
  a.onMethodCall(call,new MethodChannel.Result(){
   public void success(Object value){send(id,codec.encodeSuccessEnvelope(value));}
   public void error(String error,String msg,Object details){send(id,codec.encodeErrorEnvelope(error,null,details));}
   public void notImplemented(){throw new AssertionError();}
  });
  switch(call.method){
   case "openSharedInvite":
    if(m.holdAd && m.published()){
     m.holdAd=false;m.failures++;
     // Execute the actual callback deadline, then deliver late success.
     var late=m.advertise;
     android.os.Handler.advance(1501L);
     late.onSuccess();
    }
    break;
   case "createOwnerGroup":
    if((mode&64)!=0 && !busy){busy=true;m.create.onFailure(2);break;}
    m.state.groupOwnerAddress=address(slot);m.state.groupFormed=m.state.isGroupOwner=true;
    if((mode&4)!=0)c.info();
    m.create.onSuccess();
    if((mode&2)!=0)c.info();
    for(var p:all.values())p.deliver(this);
    break;
   case "discoverPeers":
    if((mode&8)!=0){m.state.groupFormed=true;m.state.isGroupOwner=false;c.info();m.state.groupFormed=false;}
    for(var p:all.values())deliver(p);
    break;
   case "connectPeer":
    if((mode&128)!=0 && !busy){busy=true;m.dial.onFailure(2);break;}
    m.state.isGroupOwner=false;
    if((mode&16)!=0){m.state.groupFormed=m.state.isGroupOwner=true;c.info();m.state.isGroupOwner=false;}
    if((mode&32)!=0){m.state.groupFormed=true;c.info();break;}
    if((mode&4)!=0)m.state.groupFormed=true;
    m.dial.onSuccess();m.state.groupFormed=true;
    if((mode&4)==0)c.info();
    break;
   case "stopAll":m.txt=null;break;
  }
 }
 public static void main(String[] args)throws Exception{
  var reader=new BufferedReader(new InputStreamReader(System.in));String line;
  while((line=reader.readLine())!=null){
    String[] tokens=line.split(" ",4);
    all.computeIfAbsent(Integer.valueOf(tokens[1]),TcpRig::new).act(tokens[0],tokens[2],ByteBuffer.wrap(Base64.getDecoder().decode(tokens[3])).order(ByteOrder.nativeOrder()));
  }
 }
}
