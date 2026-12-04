# Forma Ponte

App iPhone che legge da Salute tutti i dati utili su salute, forma e recupero e li esporta con una riga per giorno (CSV e JSON).

**Notte (solo Apple Watch, dentro la finestra del sonno):** inizio e fine, fasi (core, profondo, REM, sveglio), efficienza, VFC RMSSD calcolata dai battiti uno per uno, SDNN di Apple, FC minima (media mobile su 5), FC media, respiro, SpO2 media e minima, temperatura del polso, disturbi della respirazione.

**Giorno:** FC a riposo, camminando, media/minima/massima, SDNN del giorno, recupero FC a 1 minuto, VO2max, respiro, SpO2; passi, distanze, piani, calorie attive e a riposo, minuti di esercizio e in piedi, ore in piedi, sforzo fisico, luce del giorno; ciclismo (km, potenza, cadenza, velocità, FTP); camminata e mobilità; peso, massa grassa e magra, IMC, pressione; rumore, acqua, caffeina, consapevolezza.

**Allenamenti del giorno:** numero, durata, calorie, distanza, FC media e potenza media pesate sulla durata, tipo.

Periodo: oggi, 7, 30 o 90 giorni. I dati assenti restano vuoti.

## Compilazione

Ogni push su `main` compila l'app sui Mac di GitHub e pubblica `FormaPonte.ipa` (non firmato) nella release **ultima**. L'.ipa si installa con SideStore.
