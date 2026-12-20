    // Host-only probes using the unmodified production link and the project's Phone and Contact.
    @Test fun splitWithNoFounder() {
        val a = Phone().apply { replica.create(flags); point() }
        val b = Phone(); val c = Phone(); val d = Phone(); val e = Phone()
        a.invite(b).close(); a.invite(c).close()
        // A disappears. No calls to A from here, partitions cannot see each other.
        b.reboot(); c.reboot()
        b.point(); c.point()
        b.invite(d).close(); c.invite(e).close()
        d.point(); e.point()
        assertFalse(b.replica.isMember(e.key.id))
        assertFalse(c.replica.isMember(d.key.id))
        d.reconnect(e).close() // previously unknown, no invitation
        b.reconnect(d).close(); c.reconnect(e).close()
        b.reconnect(c).close()
        val survivors = listOf(b,c,d,e)
        survivors.forEach {
            it.reboot()
            assertTrue(it.replica.mayInvite())
            assertEquals(5, it.replica.authority!!.memberIds().size)
            assertArrayEquals(b.replica.bundle(), it.replica.bundle())
            assertEquals(5, it.replica.visible().count())
        }
        // C cannot revoke A's grant to B. The root has no ticket issued by C either.
        val ticket = c.replica.authority!!.membership(b.key.id)!!.ticket
        assertThrows(IllegalArgumentException::class.java) { c.replica.revoke(ticket) }
        assertTrue(c.replica.isMember(b.key.id))
        assertTrue(c.replica.isMember(e.key.id))
        // D was admitted by B. B can revoke its own grant and C learns it later.
        b.replica.revoke(b.replica.authority!!.membership(d.key.id)!!.ticket)
        assertTrue(c.replica.isMember(d.key.id))
        b.reconnect(c).close(); c.reboot()
        assertFalse(c.replica.isMember(d.key.id))
        assertEquals(0, c.count(d))
        assertTrue(c.replica.isMember(e.key.id))
        println("A absent: concurrent B+D and C+E, D/E reconnect, 4 restored replicas, 5 records each; issuer-only revocation confirmed")
    }

    @Test fun twoValidPartitionsCannotMergeAtCapacity() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone(); val c = Phone()
        a.invite(b).close(); a.invite(c).close()
        repeat(16) { a.invite(Phone()).close() }
        b.reconnect(a).close(); c.reconnect(a).close()
        assertEquals(19, b.replica.authority!!.memberIds().size)
        assertArrayEquals(b.replica.bundle(), c.replica.bundle())
        b.invite(Phone()).close(); c.invite(Phone()).close()
        val left = b.replica.bundle(); val right = c.replica.bundle()
        assertEquals(20, b.replica.authority!!.memberIds().size)
        assertEquals(20, c.replica.authority!!.memberIds().size)
        assertThrows(IllegalArgumentException::class.java) { b.replica.merge(right) }
        assertThrows(IllegalArgumentException::class.java) { c.replica.merge(left) }
        assertArrayEquals(left, b.replica.bundle()); assertArrayEquals(right, c.replica.bundle())
        println("19+1+1: both 20-member states valid, merge rejected in BOTH orders (expected limitation)")
    }

    @Test fun interruptedOffersConsumeBudget() {
        val a = Phone().apply { replica.create(flags) }
        val target = Phone()
        // Simulate connection loss immediately after each offer has been committed.
        repeat(32) { a.replica.makeOffer(target.key.publicKey) }
        a.reboot()
        assertEquals(1, a.replica.authority!!.memberIds().size)
        assertTrue(a.replica.mayInvite())
        assertThrows(IllegalArgumentException::class.java) { a.replica.makeOffer(target.key.publicKey) }
        println("32 undelivered offers, 1 member, mayInvite true yet next offer rejected after reboot")
    }

    @Test fun threeNodeWire() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone(); val c = Phone()
        a.invite(b).close(); a.invite(c).close()
        val phones = listOf(b, a, c) // B is GO, not A
        val rooms = phones.mapIndexed { i,p -> SharedOutingRoom(p.replica, i == 0, p.flags) }
        val q = ArrayDeque<Pair<Int,SharedOutingRoom.Write>>()
        var bytes = 0L; var frames = 0
        fun push(i: Int, batch: List<SharedOutingRoom.Write>) {
            batch.forEach { q.add(i to it) }
        }
        fun drain() {
            while (q.isNotEmpty()) {
                val (i,w) = q.removeFirst()
                val j = if (i == 0) w.slot + 1 else 0
                bytes += 4 * ((w.frame.size + 2) / 3) + 1
                check(++frames < 20000)
                push(j, rooms[j].receive(if (j == 0) i - 1 else 0, w.frame) {
                    it.liveSample(1, phones[j].wall, 123, 456, 30)
                })
            }
        }
        for (i in 1..2) {
            push(0,rooms[0].open(i-1,false)); push(i,rooms[i].open(0,false)); drain()
        }
        frames = 0; bytes = 0
        repeat(719) {
            phones.forEach { p -> p.wall += 5000; p.elapsed += 5000 }
            rooms.forEachIndexed { i,r -> push(i,r.pulse()) }
            drain()
            rooms.forEach { r -> assertEquals(2, r.connected.count { it.direct() != null }) }
        }
        assertEquals(719 * 16, frames)
        println("P9 LIVE 719 fresh supports, 6 directions, frames=$frames Base64+LF=$bytes")
        // Owner B vanishes; no data from that owner is needed for A-C recovery.
        rooms[1].close(); rooms[2].close()
        a.reconnect(c).close()
    }

    @Test fun measuredHistoryOnColdAndWarmLink() {
        val carrier = Phone().apply { replica.create(flags) }
        val dest = Phone()
        val authors = List(6) { Phone() }
        authors.forEach { carrier.invite(it).close() }
        carrier.invite(dest).close()
        for (author in authors) {
            repeat(180) { author.point(it) }
            author.reconnect(carrier).close()
        }
        dest.reconnect(carrier).close()
        for (author in authors) {
            repeat(180) { author.point(it + 180) }
            author.reconnect(carrier).close()
        }
        fun measure(label: String, expect: Int) {
            val x = SharedOutingLink(carrier.replica, true, false, carrier.flags)
            val y = SharedOutingLink(dest.replica, false, false, dest.flags)
            val q = ArrayDeque<Pair<SharedOutingLink,ByteArray>>()
            q.add(y to x.start()); q.add(x to y.start())
            var bytes = 0; var binary = 0; var frames = 0
            while (q.isNotEmpty()) {
                val (to,f) = q.removeFirst()
                check(++frames < 2000)
                binary += f.size; bytes += 4 * ((f.size + 2) / 3) + 1
                to.receive(f).forEach { q.add((if (to === x) y else x) to it) }
            }
            assertTrue(x.idle && y.idle)
            assertEquals(expect, x.dataSent); assertEquals(0,y.dataSent)
            assertEquals(2160,dest.replica.visible().count())
            println("P9 $label DATA=$expect pages=${x.offeredPages}+${y.offeredPages} frames=$frames binary=$binary Base64+LF=$bytes")
            x.close(); y.close()
        }
        carrier.reboot(); dest.reboot()
        measure("H2 cold both ways",1080)
        measure("same warm",0)
        dest.reboot(); carrier.reboot()
        measure("same cold",0)
    }
