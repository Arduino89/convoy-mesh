package com.example.convoy_mesh;


// Real book with an externally advanced monotonic clock. No live Android APIs.
public final class LifetimeProbe {
    public static void main(String[] args) throws Exception {
        long[] time = {0};
        var book = new P1Book(() -> time[0]);
        var t = book.turn(1);
        var l = t.listener();
        l.installed();
        time[0] = 239000;
        l.entry("txt");
        t.time("end");
        var pending = t.request("final");
        time[0] = 240000;
        l.entry("txt");
        var edge = book.read();
        time[0] = 240700;
        var before = book.read();
        pending.invoke("started");
        l.entry("txt");
        var after = book.read();
        boolean bounded = edge.get("partial") == 1 && edge.get("T1.L1.txt.in") == 1;
        boolean kept = after.get("T1.end") == 239000 && after.get("partial") == 1;
        boolean immutable = after.equals(before) && after.containsKey("T1.final.pending") &&
                !after.containsKey("T1.final.started") && !after.containsKey("T1.final.timeout");
        System.out.println("P1_NATIVE deadlineExclusive=" + bounded + " retained=" + kept +
                " pendingFrozen=" + immutable);
        var fresh = new P1Book(() -> time[0]);
        var old = fresh.turn(1).listener();
        old.installed();
        Object receipt;
        try {
            receipt = fresh.getClass().getMethod("finish").invoke(fresh);
        } catch (NoSuchMethodException prior) {
            receipt = fresh.read(); // previous EU final used the ordinary read
        }
        old.entry("txt");
        time[0] += 240100;
        boolean frozen = fresh.read().equals(receipt);
        System.out.println("P1_NATIVE stableAfterFinal=" + frozen);
        if (!frozen) throw new AssertionError("post-final TXT");
        if (!bounded || !kept || !immutable) throw new AssertionError("P1 boundary");
    }
}
