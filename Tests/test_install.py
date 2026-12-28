from datetime import datetime, timedelta
from unittest import TestCase, main
from Tools.install_phone import choose, validate, BUNDLE

def fixture(real=True, paired=True):
    return {"hardwareProperties":{"deviceType":"iPhone","reality":"physical" if real else "simulated"},
            "deviceProperties":{"ddiServicesAvailable":True},
            "connectionProperties":{"pairingState":"paired" if paired else "unpaired","transportType":"localNetwork"}}

class InstallerTests(TestCase):
    def test_target(self):
        p=fixture()
        self.assertIs(choose([fixture(False),p]),p)
        for devices in [[],[fixture(False)],[fixture(paired=False)],[p,fixture()]]:
            self.assertRaises(ValueError,choose,devices)

    def test_network_discovery(self):
        p=fixture()
        p["hardwareProperties"]={"deviceType":"iPhone","platform":"iOS"}
        self.assertIs(choose([p]),p)
        p["connectionProperties"]["transportType"]="sameMachine"
        self.assertRaises(ValueError,choose,[p])

    def test_profile(self):
        now=datetime(2026,12,21)
        end=now+timedelta(days=7)
        p={"Entitlements":{"application-identifier":"TEST."+BUNDLE},
           "TeamIdentifier":["TEST"],"ProvisionedDevices":["A"],"ExpirationDate":end}
        self.assertEqual(validate(p,BUNDLE,"a",now),end)
        for args in [(BUNDLE,"B",now),("other","A",now),(BUNDLE,"A",end)]:
            self.assertRaises(ValueError,validate,p,*args)
if __name__=="__main__":
    main()
