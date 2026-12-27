import org.junit.runner.*;
class Subset {
 public static void main(String[] args) throws Exception {
   var suite = Class.forName("com.example.convoy_mesh.SharedOutingIntegrationTest");
   int failed = 0;
   for (String name : args) {
     Result r = new JUnitCore().run(Request.method(suite, name));
     for (var failure : r.getFailures()) {
       System.out.println(failure.getTrace());
     }
     System.out.println(name + " executed=" + r.getRunCount() + " failed=" + r.getFailureCount());
     if (!r.wasSuccessful() || r.getRunCount()!=1) failed++;
   }
   if (failed>0) System.exit(1);
 }
}
