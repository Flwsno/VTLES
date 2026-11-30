+++
featureImage = "https://calabruix.es/ca/posts/docker/compose/featured.webp"
summary = "Gestió d’aplicacions multi-contenidor amb Docker Compose"
categories = ["Ensenyament", "Virtualització"]
tags = ["Docker", "Compose"]
title = "Gestió amb Compose"
description = "Gestió d'aplicacions multi-contenidor amb Docker Compose"
+++

Aquests articles són els apunts de classe d’una unitat temàtica de l’assignatura Desplegament i Administració de Contenidors del segon curs del <abbr title="Cicle Formatiu de Grau Superior">CFGS</abbr> en Administració de Sistemes Informàtics i Xarxes al <abbr title="Centre Integrat de Formació Professional">CIFP</abbr> [Francesc de Borja Moll](https://cifpfbmoll.eu/) de Palma.

Aquesta sèrie d’articles cobreix Docker Compose, l’eina que permet definir i executar aplicacions multi-contenidor a partir d’un fitxer YAML. Partint dels coneixements previs de Docker Engine, el contingut explora l’estructura dels fitxers Compose, la gestió de serveis, xarxes i volums, l’ús de variables d’entorn, i els fluxos de treball habituals en entorns de desenvolupament.

Cada tema combina explicacions teòriques amb exemples pràctics i exercicis, preparant l’alumnat per gestionar aplicacions complexes localment abans de fer el salt a l’orquestració amb Docker Swarm.

## Continguts de la sèrie

1.  [Fonaments de Docker Compose](/ca/posts/docker/compose/fonaments/): Aprèn els fonaments de Docker Compose, com definir serveis amb el fitxer `compose.yaml`, les comandes essencials per gestionar el cicle de vida dels contenidors i les convencions de noms automàtiques que aplica Compose.
2.  [Variables d’entorn i configuració](/ca/posts/docker/compose/variables-entorn/): Gestió de la configuració amb variables d’entorn, fitxers .env, directiva env\_file i bones pràctiques de seguretat.
3.  [Xarxes i comunicació](/ca/posts/docker/compose/xarxes/): Configuració de xarxes Docker Compose, aïllament frontend/backend, resolució DNS i comunicació entre serveis.
4.  [Persistència i seguretat](/ca/posts/docker/compose/volums/): Gestió de volums Docker Compose, persistència de dades, bind mounts, còpies de seguretat i restauració.
5.  [Construcció d’imatges](/ca/posts/docker/compose/build-imatges/): Construcció d’imatges personalitzades amb Docker Compose, multi-stage builds i bones pràctiques.
6.  [Healthchecks i dependències](/ca/posts/docker/compose/healthchecks-dependencies/): Configuració de healthchecks, gestió de dependències entre serveis i policymes de reinici amb Docker Compose.
7.  [Perfils i entorns a Docker Compose](/ca/posts/docker/compose/perfils-entorns/): Gestió de perfils per activar serveis selectivament i configuració de múltiples entorns amb Docker Compose.
8.  [Secrets a Docker Compose](/ca/posts/docker/compose/secrets/): Gestió segura de credencials amb variables d’entorn, fitxers i Docker Secrets.
9.  [Tècniques avançades](/ca/posts/docker/compose/avancat/): Escalat, límits de recursos, logging, extensions YAML, contenidors d’inicialització i integració amb Traefik.
10.  [Pràctica final de desplegament amb Docker Compose](/ca/posts/docker/compose/practica/): Desplegament complet d’una aplicació web amb proxy invers, API, base de dades, cache i cues de missatges.
