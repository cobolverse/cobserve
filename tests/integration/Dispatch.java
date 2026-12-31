// SPDX-License-Identifier: MIT
// Java 17+ W3C parent for the local, synthetic trace fixture.
import java.net.URI;
import java.net.http.*;
import java.nio.file.*;
import java.security.SecureRandom;
import java.util.HexFormat;
public class Dispatch {
  static String id(int n) {
    byte[] bytes=new byte[n]; new SecureRandom().nextBytes(bytes);
    return HexFormat.of().formatHex(bytes);
  }
  public static void main(String[] args) throws Exception {
    String trace=id(16), span=id(8);
    long start=System.currentTimeMillis()*1000000L;
    var child=new ProcessBuilder("python3","tests/integration/child.py", trace,span,args[0]).inheritIO().start();
    if(child.waitFor()!=0) throw new IllegalStateException("child failed");
    long end=System.currentTimeMillis()*1000000L;
    String body="""
      {"resourceSpans":[{"resource":{"attributes":[{"key":"service.name","value":{"stringValue":"java"}}]},
      "scopeSpans":[{"spans":[{"traceId":"%s","spanId":"%s","name":"dispatch","startTimeUnixNano":"%d","endTimeUnixNano":"%d"}]}]}]}
      """.formatted(trace,span,start,end);
    var token=Files.readString(Path.of(System.getenv("TEST_KEYS"),"collector")).strip();
    var request=HttpRequest.newBuilder(URI.create("http://127.0.0.1:4318/v1/traces"))
        .header("Content-Type","application/json").header("Authorization","Bearer "+token)
        .POST(HttpRequest.BodyPublishers.ofString(body)).build();
    if(HttpClient.newHttpClient().send(request,HttpResponse.BodyHandlers.discarding()).statusCode()!=200)
      throw new IllegalStateException("collector failed");
    System.out.println(trace);
  }
}
