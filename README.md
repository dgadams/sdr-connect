# sdrconnect
## Containerized SDRconnect server for AMD64.
### Allows for remote operation of an SDRplay device
- Version 1.0.12  of SDRconnect.
- Based on Debian Linux Trixie.
- This image allows either server or websocket mode depending
  on the compose script used. 
- There are two images
  - dgadams/sdrconnect:server       sdrconnect in server mode
  - dgadams/sdrconnect:headless     headless winsock
  
 - Github project link: https://github.com/dgadams/sdr-connect
 - the project provides example docker compose files
 
### example /etc/udev/rules.d/66-sdrplay.rules file that must live on the docker host machine.
```
SUBSYSTEMS=="usb", ATTRS{idVendor}=="1df7", MODE:="0666"
```
#### Notes:
 - This is an AMD64 image and will not work on a raspberry pi.
 - Caution if running other docker containers that talk to the sdrplay device
   he who gets the resource first, wins.
 - Headless and Server can run at the same time but depending on your websocket application
   they may not be able to share the same SDR device.
 - This project uses licensed software from https://sdrplay.com.
