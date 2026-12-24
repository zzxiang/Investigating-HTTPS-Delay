# Need Administrator privilige
netsh advfirewall firewall add rule name="Zhixiang.Investigating-HTTPS-Delay" dir=out action=block remoteip=any profile=any enable=yes
