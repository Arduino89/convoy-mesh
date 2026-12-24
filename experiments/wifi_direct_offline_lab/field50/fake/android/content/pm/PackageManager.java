package android.content.pm;

public class PackageManager  {

public boolean supported=true;
public boolean hasSystemFeature(String s){return supported;}
public PackageInfo getPackageInfo(String s,PackageInfoFlags f){throw new IllegalArgumentException();}
public PackageInfo getPackageInfo(String s,int f){throw new IllegalArgumentException();}
public static class PackageInfoFlags { public static PackageInfoFlags of(long l){return new PackageInfoFlags();} }

}
