+++
featureImage = "https://calabruix.es/ca/posts/docker/swarm/featured.webp"
summary = "Orquestració de contenidors en clústers amb Docker Swarm"
categories = ["Ensenyament", "Virtualització"]
tags = ["Docker", "Swarm"]
title = "Orquestració amb Swarm"
description = "Orquestració de contenidors en clústers amb Docker Swarm"
+++

Aquests articles són els apunts de classe d’una unitat temàtica de l’assignatura Desplegament i Administració de Contenidors del segon curs del <abbr title="Cicle Formatiu de Grau Superior">CFGS</abbr> en Administració de Sistemes Informàtics i Xarxes al <abbr title="Centre Integrat de Formació Professional">CIFP</abbr> [Francesc de Borja Moll](https://cifpfbmoll.eu/) de Palma.

Aquesta sèrie d’articles introdueix l’orquestració de contenidors amb Docker Swarm, la solució nativa de Docker per gestionar aplicacions distribuïdes en múltiples màquines.

Partint dels coneixements previs de [Docker](/ca/posts/docker/engine/) i [Docker Compose](/ca/posts/docker/compose/), el contingut avança progressivament des dels conceptes fonamentals d’arquitectura (nodes manager i worker, serveis, tasques) fins a aspectes avançats com les actualitzacions sense downtime, la gestió de xarxes overlay, la persistència de dades en entorns distribuïts, i la configuració segura amb secrets.

Cada tema combina explicacions teòriques amb exemples pràctics i exercicis per consolidar els coneixements, preparant l’alumnat per desplegar i mantenir aplicacions en clústers Docker Swarm.

## Continguts de la sèrie

1.  [Introducció a Docker Swarm](/ca/posts/docker/swarm/introduccio/): Què és l’orquestració de contenidors i quins són els conceptes fonamentals de Docker Swarm.
2.  [Creació i gestió d’un clúster Docker Swarm](/ca/posts/docker/swarm/creacio/): Com inicialitzar un clúster Docker Swarm, afegir nodes i gestionar-los.
3.  [Serveis a Docker Swarm](/ca/posts/docker/swarm/serveis/): Diferència entre contenidor i servei, creació de serveis, modes de desplegament i gestió de rèpliques.
4.  [Actualització i manteniment de serveis](/ca/posts/docker/swarm/actualitzacio/): Rolling updates, rollback, gestió de fallades i actualitzacions sense downtime.
5.  [Xarxes a Docker Swarm](/ca/posts/docker/swarm/xarxes/): Xarxes overlay, descobriment de serveis, balanceig de càrrega i routing mesh.
6.  [Persistència de dades a Swarm](/ca/posts/docker/swarm/persistencia/): Reptes de la persistència en entorns distribuïts, volums locals i estratègies per a serveis amb estat.
7.  [De Docker Compose a Docker Swarm amb Stacks](/ca/posts/docker/swarm/stacks/): Desplegament d’aplicacions multi-servei amb Docker Stack i fitxers Compose.
8.  [Configuració i secrets](/ca/posts/docker/swarm/configuracio-secrets/): Gestió segura de configuració i credencials amb Docker Configs i Docker Secrets.
9.  [Desplegament d’una aplicació Django amb Swarm](/ca/posts/docker/swarm/exemple-complet/): Cas pràctic complet: desplegament d’una aplicació Django amb Traefik, PostgreSQL, Redis i Celery.
10.  [Automatització del desplegament](/ca/posts/docker/swarm/automatitzacio/): Scripts de desplegament, gestió automatitzada de configs i secrets, i pipelines de desplegament.
11.  [Estratègies de desplegament avançades](/ca/posts/docker/swarm/estrategies-desplegament/): Rolling updates, desplegaments Blue-Green, rollback i gestió de fallades.
12.  [Alta disponibilitat i producció](/ca/posts/docker/swarm/alta-disponibilitat/): Múltiples managers, xifratge de xarxes, backups i consideracions per a entorns de producció.
13.  [Monitorització i troubleshooting](/ca/posts/docker/swarm/monitoritzacio-troubleshooting/): Diagnòstic, depuració, logs centralitzats i monitorització amb Grafana Stack.
14.  [Pràctica final de Docker Swarm](/ca/posts/docker/swarm/practica-final/): Exercici integrador: desplegament complet d’una aplicació Django en un clúster Docker Swarm.
