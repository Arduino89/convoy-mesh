import contextlib
import hashlib
import io
import json
import unittest
import uuid
from unittest.mock import Mock

from destination import probe, validate


class Destination(unittest.TestCase):
    def test_binding(self):
        token = "phc_" + uuid.uuid4().hex
        digest = hashlib.sha256(token.encode()).hexdigest()
        self.assertIn("absent", validate(token, ""))
        self.assertIn("matched", validate(token, digest))
        for bad in ["", "phc_short", token + " ", "phc_synthetic_" + token, "phc_placeholder_" + token]:
            with self.assertRaises(SystemExit):
                validate(bad, "")
        for pin in [" ", "bad", "0"*64, digest+"\n"]:
            with self.assertRaises(SystemExit):
                validate(token, pin)

    def test_one_request_even_when_ambiguous(self):
        for status, body, ok in [(200,b'{"status":1}',True),
                                 (200,b'{"status":"Ok","quota_limited":[]}',True),
                                 (200,b'{"status":1,"quota_limited":["events"]}',False),
                                 (200,b'{"status":true}',False), (200,b'',False),
                                 (302,b'',False), (429,b'',False), (None,b'',False)]:
            conn = Mock()
            if status is None:
                conn.getresponse.side_effect = TimeoutError("private-fixture")
            conn.getresponse.return_value.status = status
            conn.getresponse.return_value.read.return_value = body
            with contextlib.redirect_stdout(io.StringIO()) as log:
                if ok:
                    probe("private-fixture",conn)
                else:
                    with self.assertRaises(SystemExit) as failure:
                        probe("private-fixture",conn)
                    self.assertNotIn("private-fixture",str(failure.exception))
            self.assertNotIn("private-fixture",log.getvalue())
            conn.request.assert_called_once()
            conn.close.assert_called_once()
            method, path, raw, _ = conn.request.call_args.args
            self.assertEqual((method,path),("POST","/batch/"))
            data = json.loads(raw)
            self.assertEqual(set(data),{"api_key","batch"})
            [event] = data["batch"]
            self.assertEqual(set(event),{"event","uuid","properties"})
            self.assertEqual(event["event"],"aware_lab_destination_probe")
            self.assertEqual(uuid.UUID(event["uuid"]).version,4)
            props = event["properties"]
            self.assertRegex(props.pop("distinct_id"),r"^synthetic-[0-9a-f]{32}$")
            self.assertEqual(props,{"synthetic":True,"$geoip_disable":True,"$process_person_profile":False})


if __name__ == "__main__":
    unittest.main()
