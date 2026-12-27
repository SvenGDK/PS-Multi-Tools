# Connect a console

Computer and console have to be in the same network. Enter the IP address of the console once in **Settings > Console addresses**. All tools use it.

You find the address on the console:

| Console | Menu |
| --- | --- |
| PS3 | Settings > Network Settings > Settings and Connection Status List |
| PS4 | Settings > Network > View Connection Status |
| PS5 | Settings > Network > Connection Status > View Connection Status |

Give the console a fixed address in your router, otherwise it can change after a restart.

## Services on the console

A console only answers when a service runs on it. These services belong to custom firmware or to payloads.

### PS3

| Service | Port | Provided by |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Web interface | 80 | webMAN MOD |

### PS4

| Service | Port | Provided by |
| --- | --- | --- |
| Payload receiver | 9090 | GoldHEN (BinLoader Server). It ends after every payload and has to be turned on again |
| Payload receiver | 9020, 9021 | exploit hosts, ELF loader |
| FTP | 2121 | GoldHEN |

### PS5

| Service | Port | Provided by |
| --- | --- | --- |
| ELF loader | 9020, 9021 | exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Kernel log | 3232, 9081 | klogsrv, etaHEN |
| Package installer | 9090, 12800 | etaHEN |
| Web interface | 8080 | websrv |
| Shell | 2323 | shsrv |
| Payload manager | 8084 | Payload Manager |

The tool **Port check** on the PS5 page shows which of them answer.

## Order on the PS5

1. Start the exploit for your firmware. The tab **Guides** has the links.
2. Send an ELF loader or etaHEN when the exploit does not start one.
3. Send `ftpsrv` or etaHEN before you use a tool that needs FTP.
4. Open the tool in PS Multi Tools.

The payloads are in the tab **Downloads**. The tool **Payload sender** sends them.

## Services on the computer

Some functions work the other way round, the console connects to the computer:

| Function | Port on the computer |
| --- | --- |
| PS3 network server (ps3netsrv) | 38008 |
| Package sender for the PS5 | shown on the page of the tool |

The firewall has to allow these connections. Windows asks at the first start of the service, choose private networks. On Linux allow the port, for example with `sudo ufw allow 38008/tcp`.

## The console does not answer

1. Check that the service is running. After a restart of the console it has to be started again.
2. Check the IP address on the console. It can have changed.
3. Open **Port check** for the PS5, or the web interface of webMAN MOD for the PS3.
4. Rest mode turns the network services off.
5. On macOS allow PS Multi Tools under System Settings > Privacy and Security > Local Network.
6. A VPN on the computer can hide the home network. Turn it off for a test.
