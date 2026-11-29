extension Copy {
    static let additional: [String: [String]] = Dictionary(uniqueKeysWithValues:
        translations.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 6, let key = fields.first else { return nil }
            return (key, Array(fields.dropFirst()))
        }
    )

    private static let translations = """
Prepare|Préparer|Prepara|Preparar|Preparar|Vorbereiten
Keys|Clés|Chiavi|Claves|Chaves|Schlüssel
Key versions|Versions de clés|Versioni delle chiavi|Versiones de claves|Versões de chaves|Schlüsselversionen
Manage key versions…|Gérer les versions de clés…|Gestisci versioni delle chiavi…|Gestionar versiones de claves…|Gerir versões de chaves…|Schlüsselversionen verwalten…
Add a key version…|Ajouter une version de clé…|Aggiungi una versione…|Añadir una versión de clave…|Adicionar uma versão de chave…|Schlüsselversion hinzufügen…
Import existing keys|Importer les clés existantes|Importa chiavi esistenti|Importar claves existentes|Importar chaves existentes|Vorhandene Schlüssel importieren
No key versions yet.|Aucune version de clé.|Nessuna versione disponibile.|Todavía no hay versiones de claves.|Ainda não existem versões de chaves.|Noch keine Schlüsselversionen.
Key version name|Nom de la version|Nome della versione|Nombre de la versión|Nome da versão|Versionsname
Save|Enregistrer|Salva|Guardar|Guardar|Sichern
Profiles|Profils|Profili|Perfiles|Perfis|Profile
Rename…|Renommer…|Rinomina…|Cambiar nombre…|Mudar o nome…|Umbenennen…
Import pending|Import en attente|Importazione in attesa|Importación pendiente|Importação pendente|Import ausstehend
Resume key import…|Reprendre l’import de la clé…|Riprendi l’importazione della chiave…|Reanudar la importación de la clave…|Retomar a importação da chave…|Schlüsselimport fortsetzen…
Private key cleanup is pending.|Le nettoyage du fichier de clé privé est en attente.|La rimozione del file privato della chiave è in sospeso.|Está pendiente la eliminación del archivo privado de la clave.|A remoção do ficheiro privado da chave está pendente.|Die Entfernung der privaten Schlüsseldatei steht aus.
Could not save the key catalogue.|Impossible d’enregistrer le catalogue de clés.|Impossibile salvare il catalogo delle chiavi.|No se pudo guardar el catálogo de claves.|Não foi possível guardar o catálogo de chaves.|Der Schlüsselkatalog konnte nicht gespeichert werden.
Removal pending|Suppression en attente|Rimozione in attesa|Eliminación pendiente|Remoção pendente|Entfernung ausstehend
Remove this key version?|Supprimer cette version de clé ?|Rimuovere questa versione?|¿Eliminar esta versión de clave?|Remover esta versão de chave?|Diese Schlüsselversion entfernen?
Enter a valid name for the key version.|Saisissez un nom de version valide.|Inserisci un nome di versione valido.|Introduce un nombre de versión válido.|Introduza um nome de versão válido.|Gib einen gültigen Versionsnamen ein.
Choose key version|Choisir la version de clé|Scegli la versione della chiave|Elegir versión de clave|Escolher versão da chave|Schlüsselversion auswählen
Choose a different name for this key version.|Choisissez un autre nom pour cette version de clé.|Scegli un altro nome per questa versione.|Elige otro nombre para esta versión.|Escolha outro nome para esta versão de chave.|Wähle einen anderen Namen für diese Schlüsselversion.
Choose another key for profiles|Choisir une autre clé pour les profils|Scegli un’altra chiave per i profili|Elegir otra clave para los perfiles|Escolher outra chave para os perfis|Anderen Schlüssel für Profile auswählen
Choose a key version in Keys before building.|Choisissez une version dans Clés avant de compiler.|Scegli una versione in Chiavi prima di compilare.|Elige una versión en Claves antes de compilar.|Escolha uma versão em Chaves antes de compilar.|Wähle vor dem Build eine Version unter Schlüssel.
Import the selected key version before building.|Importez la version sélectionnée avant de compiler.|Importa la versione selezionata prima di compilare.|Importa la versión seleccionada antes de compilar.|Importe a versão selecionada antes de compilar.|Importiere die ausgewählte Version vor dem Build.
Choose another key for the profiles and tasks using this version.|Choisissez une autre clé pour les profils et tâches qui utilisent cette version.|Scegli un’altra chiave per i profili e le attività che usano questa versione.|Elige otra clave para los perfiles y tareas que usan esta versión.|Escolha outra chave para os perfis e tarefas que usam esta versão.|Wähle einen anderen Schlüssel für betroffene Profile und Aufträge.
Approve key access…|Autoriser l’accès à la clé…|Autorizza l’accesso alla chiave…|Autorizar acceso a la clave…|Autorizar acesso à chave…|Schlüsselzugriff erlauben…
Allow|Autoriser|Consenti|Permitir|Permitir|Erlauben
Allow this NxNative revision to read the build key?|Autoriser cette révision de NxNative à lire la clé de compilation ?|Consentire a questa revisione di NxNative di leggere la chiave?|¿Permitir que esta revisión de NxNative lea la clave de compilación?|Permitir que esta revisão do NxNative leia a chave de compilação?|Darf diese NxNative-Revision den Build-Schlüssel lesen?
Approve key access for this NxNative revision from the queue.|Autorisez l’accès à la clé pour cette révision depuis la file d’attente.|Autorizza l’accesso alla chiave per questa revisione dalla coda.|Autoriza el acceso a la clave para esta revisión desde la cola.|Autorize o acesso à chave para esta revisão na fila.|Erlaube den Schlüsselzugriff für diese Revision in der Warteschlange.
This NxNative revision does not support managed keys.|Cette révision de NxNative ne prend pas en charge les clés gérées.|Questa revisione di NxNative non supporta le chiavi gestite.|Esta revisión de NxNative no admite claves gestionadas.|Esta revisão do NxNative não suporta chaves geridas.|Diese NxNative-Revision unterstützt keine verwalteten Schlüssel.
Restore the approved NxNative checkout before building with a key.|Rétablissez la copie approuvée de NxNative avant de compiler avec une clé.|Ripristina la copia approvata di NxNative prima di compilare con una chiave.|Restaura la copia aprobada de NxNative antes de compilar con una clave.|Restaure a cópia aprovada do NxNative antes de compilar com uma chave.|Stelle den genehmigten NxNative-Stand vor dem Build mit einem Schlüssel wieder her.
The installed NxNative checkout does not match the selected revision.|La copie installée de NxNative ne correspond pas à la révision sélectionnée.|La copia installata di NxNative non corrisponde alla revisione selezionata.|La copia instalada de NxNative no coincide con la revisión seleccionada.|A cópia instalada do NxNative não corresponde à revisão selecionada.|Der installierte NxNative-Stand stimmt nicht mit der gewählten Revision überein.
The selected key is missing from Keychain.|La clé sélectionnée est introuvable dans le Trousseau.|La chiave selezionata non è nel Portachiavi.|La clave seleccionada no está en el Llavero.|A chave selecionada não está no Porta-chaves.|Der ausgewählte Schlüssel fehlt im Schlüsselbund.
Could not create the private key file.|Impossible de créer le fichier de clé privé.|Impossibile creare il file privato della chiave.|No se pudo crear el archivo privado de la clave.|Não foi possível criar o ficheiro privado da chave.|Die private Schlüsseldatei konnte nicht erstellt werden.
NxNative could not build with the selected key version and game files.|NxNative n’a pas pu compiler avec la version de clé et les fichiers du jeu sélectionnés.|NxNative non ha potuto compilare con la versione della chiave e i file selezionati.|NxNative no pudo compilar con la versión de clave y los archivos seleccionados.|O NxNative não conseguiu compilar com a versão da chave e os ficheiros selecionados.|NxNative konnte mit der gewählten Schlüsselversion und den ausgewählten Dateien keinen Build erstellen.
This build of NXNative Flex cannot access the keys in Keychain.|Cette version de NXNative Flex ne peut pas accéder aux clés du Trousseau.|Questa build di NXNative Flex non può accedere alle chiavi nel Portachiavi.|Esta versión de NXNative Flex no puede acceder a las claves del Llavero.|Esta versão do NXNative Flex não pode aceder às chaves no Porta-chaves.|Dieser NXNative-Flex-Build kann nicht auf Schlüssel im Schlüsselbund zugreifen.
Unlock Keychain and try again.|Déverrouillez le Trousseau et réessayez.|Sblocca il Portachiavi e riprova.|Desbloquea el Llavero y vuelve a intentarlo.|Desbloqueie o Porta-chaves e tente novamente.|Entsperre den Schlüsselbund und versuche es erneut.
Keychain access was denied or cancelled.|L’accès au Trousseau a été refusé ou annulé.|Accesso al Portachiavi negato o annullato.|Se ha denegado o cancelado el acceso al Llavero.|O acesso ao Porta-chaves foi recusado ou cancelado.|Der Schlüsselbundzugriff wurde verweigert oder abgebrochen.
Choose a non-empty prod.keys file no larger than 128 KiB.|Choisissez un fichier prod.keys non vide de 128 Kio au maximum.|Scegli un file prod.keys non vuoto di massimo 128 KiB.|Elige un archivo prod.keys no vacío de hasta 128 KiB.|Escolha um ficheiro prod.keys não vazio de até 128 KiB.|Wähle eine nicht leere prod.keys-Datei mit höchstens 128 KiB.
The stored key does not match the imported file.|La clé enregistrée diffère du fichier choisi.|La chiave salvata non corrisponde al file scelto.|La clave guardada no coincide con el archivo elegido.|A chave guardada não corresponde ao ficheiro escolhido.|Der gespeicherte Schlüssel stimmt nicht mit der ausgewählten Datei überein.
Job actions|Actions de la tâche|Azioni dell’operazione|Acciones de la tarea|Ações da tarefa|Auftragsaktionen
Back|Retour|Indietro|Atrás|Voltar|Zurück
Picture|Image|Immagine|Imagen|Imagem|Bild
Performance|Performances|Prestazioni|Rendimiento|Desempenho|Leistung
Controllers and audio|Manettes et son|Comandi e audio|Mandos y sonido|Comandos e som|Controller und Ton
Compilation|Compilation|Compilazione|Compilación|Compilação|Kompilierung
Workspace||Area di lavoro|Área de trabajo|Área de trabalho|Arbeitsbereich
Install NxNative||Installa NxNative|Instalar NxNative|Instalar NxNative|NxNative installieren
Offline||Non in linea|Sin conexión|Sem ligação|Offline
Connected|Connecté|Connesso|Conectado|Ligado|Verbunden
Detected|Détecté|Rilevato|Detectado|Detetado|Erkannt
Existing bundle identifier (optional)||Identificatore app esistente (facoltativo)|Identificador de app existente (opcional)|Identificador de app existente (opcional)|Vorhandene App-ID (optional)
Leave blank for a stable identifier based on the team and game.||Lascia vuoto per usare un identificatore stabile per team e gioco.|Déjalo vacío para usar un identificador estable para el equipo y el juego.|Deixe em branco para usar um identificador estável para a equipa e o jogo.|Leer lassen, um eine stabile ID für Team und Spiel zu verwenden.
Enter a valid bundle identifier.||Inserisci un identificatore app valido.|Introduce un identificador de app válido.|Introduza um identificador de app válido.|Gib eine gültige App-ID ein.
The selected device is unavailable.||Il dispositivo selezionato non è disponibile.|El dispositivo seleccionado no está disponible.|O dispositivo selecionado está indisponível.|Das ausgewählte Gerät ist nicht verfügbar.
Queue||Coda|Cola|Fila|Warteschlange
Engine||Motore|Motor|Motor|Engine
Settings||Impostazioni|Ajustes|Definições|Einstellungen
Powered by NxNative||Basato su NxNative|Con tecnología de NxNative|Com tecnologia NxNative|Basierend auf NxNative
NxNative by seedds and contributors||NxNative di seedds e dei collaboratori|NxNative de seedds y colaboradores|NxNative de seedds e colaboradores|NxNative von seedds und Mitwirkenden
Action required||Azione richiesta|Se requiere una acción|É necessária uma ação|Aktion erforderlich
Close||Chiudi|Cerrar|Fechar|Schließen
Wait for the current operation to finish before quitting.||Attendi la fine dell’operazione prima di uscire.|Espera a que termine la operación antes de cerrar.|Aguarde pelo fim da operação antes de sair.|Warte vor dem Beenden auf den Abschluss des Vorgangs.
Use a commit from the recent NxNative main history.||Usa un commit recente del ramo principale di NxNative.|Usa un commit reciente de la rama principal de NxNative.|Use um commit recente do ramo principal do NxNative.|Verwende einen aktuellen Commit aus dem Hauptbranch von NxNative.
Choose a commit from the recent NxNative main history.||Scegli un commit recente del ramo principale di NxNative.|Elige un commit reciente de la rama principal de NxNative.|Escolha um commit recente do ramo principal do NxNative.|Wähle einen aktuellen Commit aus dem Hauptbranch von NxNative.
Install NxNative to add a game.||Installa NxNative per aggiungere un gioco.|Instala NxNative para añadir un juego.|Instale o NxNative para adicionar um jogo.|Installiere NxNative, um ein Spiel hinzuzufügen.
Game files||File del gioco|Archivos del juego|Ficheiros do jogo|Spieldateien
Game name||Nome del gioco|Nombre del juego|Nome do jogo|Spielname
Add files…||Aggiungi file…|Añadir archivos…|Adicionar ficheiros…|Dateien hinzufügen…
Choose a game folder…||Scegli una cartella del gioco…|Elegir carpeta del juego…|Escolher pasta do jogo…|Spielordner auswählen…
Add the base game, its update and any DLC you want to include.||Aggiungi il gioco base, l’aggiornamento e i DLC da includere.|Añade el juego base, su actualización y los DLC que quieras incluir.|Adicione o jogo base, a atualização e os DLC a incluir.|Füge das Basisspiel, das Update und die gewünschten DLCs hinzu.
Remove file||Rimuovi file|Quitar archivo|Remover ficheiro|Datei entfernen
Build settings||Impostazioni di compilazione|Ajustes de compilación|Definições de compilação|Build-Einstellungen
Platform||Piattaforma|Plataforma|Plataforma|Plattform
Game language||Lingua di gioco|Idioma del juego|Idioma do jogo|Spielsprache
Apple Team ID||ID del team Apple|ID del equipo Apple|ID da equipa Apple|Apple-Team-ID
Use the 10-character ID of your Apple development team in Xcode.||Usa l’ID di 10 caratteri del tuo team Apple in Xcode.|Usa el ID de 10 caracteres de tu equipo Apple en Xcode.|Use o ID de 10 caracteres da sua equipa Apple no Xcode.|Verwende die zehnstellige ID deines Apple-Entwicklerteams aus Xcode.
Install on||Installa su|Instalar en|Instalar em|Installieren auf
Export only||Solo esportazione|Solo exportar|Só exportar|Nur exportieren
Refresh||Aggiorna|Actualizar|Atualizar|Aktualisieren
Export folder||Cartella di esportazione|Carpeta de destino|Pasta de destino|Exportordner
Choose…||Scegli…|Elegir…|Escolher…|Auswählen…
None||Nessuno|Ninguna|Nenhuma|Keine Auswahl
Add…||Aggiungi…|Añadir…|Adicionar…|Hinzufügen…
Advanced settings||Impostazioni avanzate|Ajustes avanzados|Definições avançadas|Erweiterte Einstellungen
Show frame rate||Mostra frequenza fotogrammi|Mostrar los FPS|Mostrar os FPS|Bildrate anzeigen
Controller motion||Movimento del controller|Movimiento del mando|Movimento do comando|Bewegungssteuerung
Set render scale on supported games||Regola la scala di rendering per i giochi compatibili|Ajustar la escala en juegos compatibles|Ajustar a escala em jogos compatíveis|Renderskalierung für unterstützte Spiele
Render scale||Scala di rendering|Escala de renderizado|Escala de renderização|Renderskalierung
Add to queue||Aggiungi alla coda|Añadir a la cola|Adicionar à fila|Zur Warteschlange hinzufügen
Run queue||Avvia la coda|Iniciar la cola|Iniciar a fila|Warteschlange starten
Queue is empty||La coda è vuota|La cola está vacía|A fila está vazia|Die Warteschlange ist leer
Add a game to start.||Aggiungi un gioco per iniziare.|Añade un juego para empezar.|Adicione um jogo para começar.|Füge zum Start ein Spiel hinzu.
Waiting||In attesa|En espera|Em espera|Wartet
Running||In corso|En curso|Em curso|Läuft
Finished||Esportazione completata|Exportación terminada|Exportação concluída|Export abgeschlossen
Failed||Non riuscito|Error|Falhou|Fehlgeschlagen
Cancelled||Annullato|Cancelado|Cancelado|Abgebrochen
Interrupted||Interrotto|Interrumpido|Interrompido|Unterbrochen
Installed on device||Installato sul dispositivo|Instalado en el dispositivo|Instalado no dispositivo|Auf Gerät installiert
IPA exported, installation incomplete||IPA esportata, installazione incompleta|IPA exportada, instalación incompleta|IPA exportada, instalação incompleta|IPA exportiert, Installation unvollständig
Show export||Mostra esportazione|Mostrar la exportación|Mostrar exportação|Export anzeigen
Open log||Apri registro|Abrir registro|Abrir registo|Protokoll öffnen
Retry||Riprova|Reintentar|Tentar novamente|Erneut versuchen
Remove||Rimuovi|Quitar|Remover|Entfernen
Installed revision||Revisione installata|Revisión instalada|Revisão instalada|Installierte Revision
NxNative is not installed.||NxNative non è installato.|NxNative no está instalado.|O NxNative não está instalado.|NxNative ist nicht installiert.
Install recommended revision||Installa la revisione consigliata|Instalar revisión recomendada|Instalar revisão recomendada|Empfohlene Revision installieren
Check for updates||Cerca aggiornamenti|Buscar actualizaciones|Procurar atualizações|Nach Updates suchen
Return to||Torna a|Volver a|Voltar a|Zurück zu
Recent revisions||Revisioni recenti|Revisiones recientes|Revisões recentes|Neueste Revisionen
Install||Installa|Instalar|Instalar|Installieren
Install a specific commit||Installa un commit specifico|Instalar un commit concreto|Instalar um commit específico|Bestimmten Commit installieren
Full Git commit||Commit Git completo|Commit Git completo|Commit Git completo|Vollständige Git-Commit-ID
Xcode and build requirements||Xcode e requisiti di compilazione|Xcode y requisitos de compilación|Xcode e requisitos de compilação|Xcode und Build-Anforderungen
Interface language||Lingua dell’interfaccia|Idioma de la interfaz|Idioma da interface|Oberflächensprache
Selected key||Chiave selezionata|Clave seleccionada|Chave selecionada|Ausgewählter Schlüssel
Only the local path is saved.||Viene salvato solo il percorso locale.|Solo se guarda la ruta local.|Só é guardado o caminho local.|Nur der lokale Pfad wird gespeichert.
Remove selected key||Rimuovi chiave selezionata|Quitar clave seleccionada|Remover chave selecionada|Ausgewählten Schlüssel entfernen
Build profiles||Profili di compilazione|Perfiles de compilación|Perfis de compilação|Build-Profile
Profile name||Nome del profilo|Nombre del perfil|Nome do perfil|Profilname
Save current settings||Salva impostazioni attuali|Guardar ajustes actuales|Guardar definições atuais|Aktuelle Einstellungen speichern
Apply||Applica|Aplicar|Aplicar|Anwenden
Cancel||Annulla|Cancelar|Cancelar|Abbrechen
Checking revision||Verifica della revisione|Comprobando la revisión|A verificar a revisão|Revision wird geprüft
Downloading NxNative||Download di NxNative|Descargando NxNative|A descarregar o NxNative|NxNative wird geladen
Preparing Python||Preparazione di Python|Preparando Python|A preparar o Python|Python wird vorbereitet
Validating NxNative||Verifica di NxNative|Validando NxNative|A validar o NxNative|NxNative wird geprüft
Engine ready||Motore pronto|Motor listo|Motor pronto|Engine ist bereit
Checking GitHub||Ricerca su GitHub|Consultando GitHub|A consultar o GitHub|GitHub wird geprüft
Revisions loaded||Revisioni caricate|Revisiones cargadas|Revisões carregadas|Revisionen geladen
Looking for devices||Ricerca dispositivi|Buscando dispositivos|A procurar dispositivos|Geräte werden gesucht
Devices refreshed||Dispositivi aggiornati|Dispositivos actualizados|Dispositivos atualizados|Geräteliste aktualisiert
No connected device||Nessun dispositivo collegato|Ningún dispositivo conectado|Nenhum dispositivo ligado|Kein Gerät verbunden
Checking build tools||Verifica degli strumenti|Comprobando herramientas|A verificar as ferramentas|Build-Werkzeuge werden geprüft
Building game||Compilazione del gioco|Compilando el juego|A compilar o jogo|Spiel wird erstellt
Signing in Xcode||Firma in Xcode|Firmando con Xcode|A assinar com o Xcode|Signierung mit Xcode
Packing and checking IPA||Creazione e verifica dell’IPA|Empaquetando y comprobando la IPA|A criar e verificar o IPA|IPA wird gepackt und geprüft
Checking Mac application||Verifica dell’app Mac|Comprobando la aplicación Mac|A verificar a aplicação Mac|Mac-App wird geprüft
Installing on device||Installazione sul dispositivo|Instalando en el dispositivo|A instalar no dispositivo|Installation auf dem Gerät
Queue finished||Coda completata|Cola terminada|Fila concluída|Warteschlange abgearbeitet
Choose game files or a game folder.||Scegli i file o una cartella del gioco.|Elige archivos o una carpeta del juego.|Escolha ficheiros ou uma pasta do jogo.|Wähle Spieldateien oder einen Spielordner.
No supported game files found in this folder.||La cartella non contiene file di gioco compatibili.|La carpeta no contiene archivos de juego compatibles.|A pasta não contém ficheiros de jogo compatíveis.|Der Ordner enthält keine unterstützten Spieldateien.
Choose one NUP at a time.||Scegli un solo NUP alla volta.|Elige un solo NUP cada vez.|Escolha um NUP de cada vez.|Wähle jeweils eine NUP-Datei.
Choose a readable prod.keys file.||Scegli un file prod.keys leggibile.|Elige un archivo prod.keys legible.|Escolha um ficheiro prod.keys legível.|Wähle eine lesbare prod.keys-Datei.
Choose a writable export folder.||Scegli una cartella di esportazione scrivibile.|Elige una carpeta de destino con permisos de escritura.|Escolha uma pasta de destino com permissão de escrita.|Wähle einen beschreibbaren Exportordner.
Enter the 10-character Apple development Team ID from Xcode.||Inserisci l’ID Apple di 10 caratteri da Xcode.|Introduce el ID Apple de 10 caracteres de Xcode.|Introduza o ID Apple de 10 caracteres do Xcode.|Gib die zehnstellige Apple-Team-ID aus Xcode ein.
Enter a valid name for the game.||Inserisci un nome di gioco valido.|Introduce un nombre de juego válido.|Introduza um nome de jogo válido.|Gib einen gültigen Spielnamen ein.
Install NxNative before preparing a game.||Installa NxNative prima di preparare un gioco.|Instala NxNative antes de preparar un juego.|Instale o NxNative antes de preparar um jogo.|Installiere NxNative vor der Spielvorbereitung.
Build a game|Compiler un jeu|Compila un gioco|Compilar un juego|Compilar um jogo|Spiel erstellen
Import an IPA|Importer une IPA|Importa un’IPA|Importar una IPA|Importar um IPA|IPA importieren
Preparation type|Type de préparation|Tipo di preparazione|Tipo de preparación|Tipo de preparação|Art der Vorbereitung
IPA or Xcode archive|IPA ou archive Xcode|IPA o archivio Xcode|IPA o archivo de Xcode|IPA ou arquivo Xcode|IPA oder Xcode-Archiv
Choose a file…|Choisir un fichier…|Scegli un file…|Elegir archivo…|Escolher um ficheiro…|Datei auswählen…
A provisioning profile is present.|Un profil de provisionnement est présent.|È presente un profilo di provisioning.|Hay un perfil de aprovisionamiento.|Está presente um perfil de aprovisionamento.|Ein Bereitstellungsprofil ist vorhanden.
A provisioning profile is needed.|Un profil de provisionnement est nécessaire.|Serve un profilo di provisioning.|Se necesita un perfil de aprovisionamiento.|É necessário um perfil de aprovisionamento.|Ein Bereitstellungsprofil ist erforderlich.
Choose signing profile…|Choisir un profil de signature…|Scegli profilo di firma…|Elegir perfil de firma…|Escolher perfil de assinatura…|Signaturprofil auswählen…
Signing an IPA without an Xcode archive is experimental.|La signature d’une IPA seule est expérimentale.|La firma di un’IPA senza archivio Xcode è sperimentale.|Firmar una IPA sin archivo Xcode es experimental.|Assinar um IPA sem arquivo Xcode é experimental.|Das Signieren einer IPA ohne Xcode-Archiv ist experimentell.
Sign and install|Signer et installer|Firma e installa|Firmar e instalar|Assinar e instalar|Signieren und installieren
Install IPA|Installer l’IPA|Installa IPA|Instalar IPA|Instalar IPA|IPA installieren
Choose an Apple team|Choisir une équipe Apple|Scegli un team Apple|Elegir equipo Apple|Escolher equipa Apple|Apple-Team auswählen
Detect Apple team|Détecter l’équipe Apple|Rileva team Apple|Detectar equipo Apple|Detetar equipa Apple|Apple-Team erkennen
Physical devices|Appareils physiques|Dispositivi fisici|Dispositivos físicos|Dispositivos físicos|Physische Geräte
Choose a physical iPhone or iPad.|Choisissez un iPhone ou iPad physique.|Scegli un iPhone o iPad fisico.|Elige un iPhone o iPad físico.|Escolha um iPhone ou iPad físico.|Wähle ein physisches iPhone oder iPad.
Simulators|Simulateurs|Simulatori|Simuladores|Simuladores|Simulatoren
IPAs are installed on physical devices.|Les IPA s’installent sur des appareils physiques.|Le IPA si installano sui dispositivi fisici.|Las IPA se instalan en dispositivos físicos.|Os IPA são instalados em dispositivos físicos.|IPA-Dateien werden auf physischen Geräten installiert.
No simulator found.|Aucun simulateur trouvé.|Nessun simulatore trovato.|No se encontró ningún simulador.|Não foi encontrado nenhum simulador.|Kein Simulator gefunden.
Running simulator|Simulateur démarré|Simulatore avviato|Simulador iniciado|Simulador iniciado|Simulator gestartet
Stopped simulator|Simulateur arrêté|Simulatore fermo|Simulador detenido|Simulador parado|Simulator gestoppt
Imported IPA|IPA importée|IPA importata|IPA importada|IPA importado|Importierte IPA
Checking IPA|Analyse de l’IPA|Verifica dell’IPA|Comprobando la IPA|A verificar o IPA|IPA wird geprüft
IPA analyzed|IPA analysée|IPA analizzata|IPA analizada|IPA analisado|IPA analysiert
Signing IPA|Signature de l’IPA|Firma dell’IPA|Firmando la IPA|A assinar o IPA|IPA wird signiert
Finding Apple teams|Recherche des équipes Apple|Ricerca team Apple|Buscando equipos Apple|A procurar equipas Apple|Apple-Teams werden gesucht
No local Apple Development identity|Aucune identité Apple Development locale|Nessuna identità Apple Development locale|No hay una identidad Apple Development local|Nenhuma identidade Apple Development local|Keine lokale Apple-Development-Identität
Choose a provisioning profile to sign this IPA.|Choisissez un profil de provisionnement pour signer cette IPA.|Scegli un profilo di provisioning per firmare questa IPA.|Elige un perfil de aprovisionamiento para firmar esta IPA.|Escolha um perfil de aprovisionamento para assinar este IPA.|Wähle ein Bereitstellungsprofil zum Signieren dieser IPA.
The selected IPA changed after analysis.|L’IPA sélectionnée a changé après l’analyse.|L’IPA è cambiata dopo l’analisi.|La IPA ha cambiado después del análisis.|O IPA mudou após a análise.|Die IPA wurde nach der Analyse verändert.
The IPA differs from the export saved in this job.|L’IPA diffère de l’export enregistré dans cette tâche.|L’IPA non corrisponde all’esportazione salvata.|La IPA es distinta de la exportación guardada.|O IPA difere da exportação guardada.|Die IPA entspricht nicht dem gespeicherten Export.
Import this older IPA from Prepare to verify its identity.|Importez cette ancienne IPA depuis Préparer pour vérifier son identité.|Importa questa vecchia IPA da Prepara per verificarne l’identità.|Importa esta IPA anterior desde Preparar para verificar su identidad.|Importe este IPA anterior em Preparar para verificar a identidade.|Importiere diese ältere IPA unter Vorbereiten, um ihre Identität zu prüfen.
Recover the pending export before removing this job.|Récupérez l’export en attente avant de retirer cette tâche.|Recupera l’esportazione in sospeso prima di rimuovere l’operazione.|Recupera la exportación pendiente antes de quitar la tarea.|Recupere a exportação pendente antes de remover esta tarefa.|Stelle den ausstehenden Export wieder her, bevor du den Auftrag entfernst.
The provisioning profile does not authorize the selected device.|Le profil n’autorise pas l’appareil sélectionné.|Il profilo non autorizza il dispositivo selezionato.|El perfil no autoriza el dispositivo seleccionado.|O perfil não autoriza o dispositivo selecionado.|Das Profil erlaubt das ausgewählte Gerät nicht.
Choose an app built for a physical iPhone or iPad.|Choisissez une app compilée pour un iPhone ou iPad physique.|Scegli un’app compilata per un iPhone o iPad fisico.|Elige una app compilada para un iPhone o iPad físico.|Escolha uma app compilada para um iPhone ou iPad físico.|Wähle eine App für ein physisches iPhone oder iPad.
Availability of these settings depends on the game and device.|La disponibilité de ces réglages dépend du jeu et de l’appareil.|Queste opzioni dipendono dal gioco e dal dispositivo.|Estas opciones dependen del juego y el dispositivo.|Estas opções dependem do jogo e do dispositivo.|Die Verfügbarkeit hängt von Spiel und Gerät ab.
GPU targets (optional)|Cibles GPU (facultatif)|Destinazioni GPU (facoltativo)|Destinos GPU (opcional)|Destinos GPU (opcional)|GPU-Ziele (optional)
Use NxNative's automatic GPU choice if unsure.|En cas de doute, utilisez le choix automatique de NxNative.|In caso di dubbio, usa la scelta automatica di NxNative.|Si tienes dudas, usa la opción automática de NxNative.|Em caso de dúvida, use a opção automática do NxNative.|Im Zweifel die automatische GPU-Auswahl von NxNative verwenden.
Prebake shaders|Précompiler les shaders|Precompila gli shader|Precompilar sombreadores|Pré-compilar shaders|Shader vorkompilieren
Compile only shaders seen in playtests|Compiler les shaders observés en jeu|Compila solo gli shader osservati nei test|Compilar solo sombreadores vistos en pruebas|Compilar apenas shaders observados nos testes|Nur in Spieltests erfasste Shader kompilieren
Reset advanced settings|Réinitialiser les réglages avancés|Ripristina impostazioni avanzate|Restablecer ajustes avanzados|Repor definições avançadas|Erweiterte Einstellungen zurücksetzen
Game default|Valeur par défaut du jeu|Valore del gioco|Valor del juego|Valor do jogo|Spielstandard
On|Activé|Attivo|Activado|Ativado|An
Off|Désactivé|Disattivo|Desactivado|Desativado|Aus
Target frame rate|Cible FPS|Frequenza fotogrammi obiettivo|FPS objetivo|FPS pretendidos|Zielbildrate
Dynamic resolution|Résolution dynamique|Risoluzione dinamica|Resolución dinámica|Resolução dinâmica|Dynamische Auflösung
Console mode|Mode console|Modalità console|Modo consola|Modo consola|Konsolenmodus
Docked|Station d’accueil|Con dock|En base|Na base|TV-Modus
Handheld|Portable|Portatile|Portátil|Portátil|Handheld
Display upscaling|Mise à l’échelle de l’affichage|Upscaling dello schermo|Escalado de pantalla|Escala do ecrã|Bildschirm-Upscaling
Game upscaling|Mise à l’échelle du jeu|Upscaling del gioco|Escalado del juego|Escala do jogo|Spiel-Upscaling
Game HDR|HDR du jeu|HDR del gioco|HDR del juego|HDR do jogo|Spiel-HDR
Texture filtering|Filtrage des textures|Filtro delle texture|Filtrado de texturas|Filtragem de texturas|Texturfilter
Display mode|Mode d’affichage|Modalità di visualizzazione|Modo de visualización|Modo de visualização|Anzeigemodus
Windowed|Fenêtré|Finestra|Ventana|Janela|Fenster
Fullscreen|Plein écran|Schermo intero|Pantalla completa|Ecrã inteiro|Vollbild
Picture mode|Mode d’image|Modalità immagine|Modo de imagen|Modo de imagem|Bildmodus
Fit|Ajuster|Adatta|Ajustar|Ajustar|Einpassen
Fill|Remplir|Riempi|Rellenar|Preencher|Ausfüllen
Rotation|Rotation|Rotazione|Rotación|Rotação|Drehung
Automatic|Automatique|Automatico|Automático|Automático|Automatisch
Landscape|Paysage|Orizzontale|Horizontal|Horizontal|Querformat
Portrait|Portrait|Verticale|Vertical|Vertical|Hochformat
Touch feedback|Retour tactile|Feedback tattile|Respuesta táctil|Resposta tátil|Haptisches Feedback
Controller vibration|Vibrations de la manette|Vibrazione del controller|Vibración del mando|Vibração do comando|Controller-Vibration
Vibration strength|Intensité des vibrations|Intensità della vibrazione|Intensidad de vibración|Intensidade da vibração|Vibrationsstärke
Minimum vibration|Seuil de vibration|Vibrazione minima|Vibración mínima|Vibração mínima|Vibrationsschwelle
Press a button to join|Appuyer pour rejoindre|Premi un tasto per unirti|Pulsa para unirte|Prima para entrar|Beitritt per Tastendruck
Switch 2 controllers|Manettes Switch 2|Controller Switch 2|Mandos Switch 2|Comandos Switch 2|Switch-2-Controller
Microphone|Microphone|Microfono|Micrófono|Microfone|Mikrofon
Microphone gain|Gain du microphone|Guadagno del microfono|Ganancia del micrófono|Ganho do microfone|Mikrofonverstärkung
Screen proportions|Proportions d’écran|Proporzioni schermo|Proporciones de pantalla|Proporções do ecrã|Seitenverhältnis
Match screen|Adapter à l’écran|Adatta allo schermo|Adaptar a la pantalla|Adaptar ao ecrã|An Bildschirm anpassen
Frame buffering|Mise en mémoire tampon des images|Buffer dei fotogrammi|Búfer de fotogramas|Buffer de fotogramas|Frame-Puffer
Metal 4 pipelines|Pipelines Metal 4|Pipeline Metal 4|Canalizaciones Metal 4|Pipelines Metal 4|Metal-4-Pipelines
Prebuild pipelines|Précompiler les pipelines|Precompila le pipeline|Precompilar canalizaciones|Pré-compilar pipelines|Pipelines vorab erstellen
Graphics encoding thread|Thread d’encodage graphique|Thread di codifica grafica|Hilo de codificación gráfica|Thread de codificação gráfica|Grafik-Encoding-Thread
Hold late frames|Conserver les images en retard|Mantieni fotogrammi in ritardo|Mantener fotogramas retrasados|Manter fotogramas atrasados|Verspätete Frames halten
Metal performance overlay|Superposition de performance Metal|Overlay prestazioni Metal|Superposición de rendimiento Metal|Sobreposição de desempenho Metal|Metal-Leistungsanzeige
completed task|tâche terminée|attività completata|tarea terminada|tarefa concluída|Auftrag abgeschlossen
completed tasks|tâches terminées|attività completate|tareas terminadas|tarefas concluídas|Aufträge abgeschlossen
incomplete installation|installation incomplète|installazione incompleta|instalación incompleta|instalação incompleta|Installation unvollständig
incomplete installations|installations incomplètes|installazioni incomplete|instalaciones incompletas|instalações incompletas|Installationen unvollständig
error|erreur|errore|error|erro|Fehler
errors|erreurs|errori|errores|erros|Fehler
Refresh to find devices.|Actualisez pour rechercher les appareils.|Aggiorna per cercare i dispositivi.|Actualiza para buscar dispositivos.|Atualize para procurar dispositivos.|Aktualisiere die Geräteliste.
Discard missing export?|Abandonner l’export introuvable ?|Scartare l’esportazione mancante?|¿Descartar la exportación que falta?|Descartar a exportação em falta?|Fehlenden Export verwerfen?
Discard missing export|Abandonner l’export introuvable|Scarta l’esportazione mancante|Descartar la exportación que falta|Descartar a exportação em falta|Fehlenden Export verwerfen
Discard missing export…|Abandonner l’export introuvable…|Scarta l’esportazione mancante…|Descartar la exportación que falta…|Descartar a exportação em falta…|Fehlenden Export verwerfen…
The archive must contain one main app.|L’archive doit contenir une seule application principale.|L’archivio deve contenere una sola app principale.|El archivo debe contener una sola app principal.|O arquivo deve conter uma única app principal.|Das Archiv muss genau eine Haupt-App enthalten.
The app has no bundle identifier.|L’application n’a pas d’identifiant.|L’app non ha un identificatore.|La app no tiene identificador.|A app não tem identificador.|Die App hat keine Bundle-ID.
The Xcode archive must contain only files and directories.|L’archive Xcode doit contenir uniquement des fichiers et des dossiers.|L’archivio Xcode deve contenere solo file e cartelle.|El archivo Xcode solo puede contener archivos y carpetas.|O arquivo Xcode só pode conter ficheiros e pastas.|Das Xcode-Archiv darf nur Dateien und Ordner enthalten.
Not enough disk space for the IPA and its export.|Espace disque insuffisant pour l’IPA et son export.|Spazio insufficiente per l’IPA e la sua esportazione.|No hay espacio suficiente para la IPA y su exportación.|Espaço insuficiente para o IPA e a exportação.|Zu wenig Speicherplatz für die IPA und ihren Export.
Not enough disk space for a private IPA copy.|Espace disque insuffisant pour une copie privée de l’IPA.|Spazio insufficiente per una copia privata dell’IPA.|No hay espacio suficiente para una copia privada de la IPA.|Espaço insuficiente para uma cópia privada do IPA.|Zu wenig Speicherplatz für eine private IPA-Kopie.
Choose an IPA file.|Choisissez un fichier IPA.|Scegli un file IPA.|Elige un archivo IPA.|Escolha um ficheiro IPA.|Wähle eine IPA-Datei.
Xcode did not export one IPA.|Xcode n’a pas exporté une IPA unique.|Xcode non ha esportato una sola IPA.|Xcode no ha exportado una única IPA.|O Xcode não exportou um único IPA.|Xcode hat keine einzelne IPA exportiert.
The provisioning profile is not authentic.|L’authenticité du profil de provisionnement n’a pas pu être confirmée.|Impossibile confermare l’autenticità del profilo di provisioning.|No se pudo confirmar la autenticidad del perfil de aprovisionamiento.|Não foi possível confirmar a autenticidade do perfil de aprovisionamento.|Das Bereitstellungsprofil konnte nicht authentifiziert werden.
The provisioning profile does not match the team or has expired.|Le profil ne correspond pas à l’équipe ou a expiré.|Il profilo non corrisponde al team o è scaduto.|El perfil no coincide con el equipo o ha caducado.|O perfil não corresponde à equipa ou expirou.|Das Profil passt nicht zum Team oder ist abgelaufen.
The signed app identifier does not match its profile.|L’identifiant de l’application signée ne correspond pas à son profil.|L’identificatore dell’app firmata non corrisponde al profilo.|El identificador de la app firmada no coincide con su perfil.|O identificador da app assinada não corresponde ao perfil.|Die ID der signierten App passt nicht zum Profil.
The profile does not authorize all app capabilities.|Le profil n’autorise pas toutes les fonctionnalités de l’application.|Il profilo non autorizza tutte le funzionalità dell’app.|El perfil no autoriza todas las funciones de la app.|O perfil não autoriza todas as funcionalidades da app.|Das Profil erlaubt nicht alle Funktionen der App.
The profile does not authorize this bundle identifier.|Le profil n’autorise pas cet identifiant d’application.|Il profilo non autorizza questo identificatore.|El perfil no autoriza este identificador.|O perfil não autoriza este identificador.|Das Profil erlaubt diese Bundle-ID nicht.
The provisioning profile cannot be used.|Ce profil de provisionnement est inutilisable.|Il profilo di provisioning non è utilizzabile.|No se puede usar este perfil de aprovisionamiento.|Não é possível usar este perfil de aprovisionamento.|Das Bereitstellungsprofil kann nicht verwendet werden.
No local Apple Development identity matches this profile.|Aucune identité Apple Development locale ne correspond à ce profil.|Nessuna identità Apple Development locale corrisponde al profilo.|Ninguna identidad Apple Development local coincide con el perfil.|Nenhuma identidade Apple Development local corresponde ao perfil.|Keine lokale Apple-Development-Identität passt zum Profil.
The profile would change this app's identity.|Le profil changerait l’identité de l’application.|Il profilo cambierebbe l’identità dell’app.|El perfil cambiaría la identidad de la app.|O perfil alteraria a identidade da app.|Das Profil würde die Identität der App ändern.
The app executable is unavailable.|L’exécutable de l’application est introuvable.|L’eseguibile dell’app non è disponibile.|No se encuentra el ejecutable de la app.|O executável da app não está disponível.|Die ausführbare Datei der App ist nicht verfügbar.
This IPA contains an encrypted executable.|Cette IPA contient un exécutable chiffré.|Questa IPA contiene un eseguibile crittografato.|Esta IPA contiene un ejecutable cifrado.|Este IPA contém um executável encriptado.|Diese IPA enthält eine verschlüsselte ausführbare Datei.
This IPA contains a Watch app. Install it with Xcode.|Cette IPA contient une application Watch. Installez-la avec Xcode.|Questa IPA contiene un’app Watch. Installala con Xcode.|Esta IPA contiene una app Watch. Instálala con Xcode.|Este IPA contém uma app Watch. Instale-a com o Xcode.|Diese IPA enthält eine Watch-App. Installiere sie mit Xcode.
The signed app does not have a bundle identifier.|L’application signée n’a pas d’identifiant.|L’app firmata non ha un identificatore.|La app firmada no tiene identificador.|A app assinada não tem identificador.|Die signierte App hat keine Bundle-ID.
The signed app does not use the requested bundle identifier.|L’application signée utilise un autre identifiant que celui demandé.|L’app firmata usa un identificatore diverso da quello richiesto.|La app firmada usa otro identificador distinto del solicitado.|A app assinada usa um identificador diferente do pedido.|Die signierte App verwendet eine andere als die angeforderte Bundle-ID.
The app signature does not match the selected team.|La signature de l’application ne correspond pas à l’équipe choisie.|La firma dell’app non corrisponde al team selezionato.|La firma de la app no coincide con el equipo seleccionado.|A assinatura da app não corresponde à equipa selecionada.|Die App-Signatur passt nicht zum ausgewählten Team.
The profile does not authorize the app signing certificate.|Le profil n’autorise pas le certificat de signature de l’application.|Il profilo non autorizza il certificato di firma dell’app.|El perfil no autoriza el certificado de firma de la app.|O perfil não autoriza o certificado de assinatura da app.|Das Profil erlaubt das Signaturzertifikat der App nicht.
The app bundle could not be read.|Impossible de lire le contenu de l’application.|Impossibile leggere il contenuto dell’app.|No se pudo leer el contenido de la app.|Não foi possível ler o conteúdo da app.|Das App-Bundle konnte nicht gelesen werden.
Use an Xcode archive to sign an app with nested code.|Utilisez une archive Xcode pour signer une application avec du code embarqué.|Usa un archivio Xcode per firmare un’app con codice incorporato.|Usa un archivo Xcode para firmar una app con código integrado.|Use um arquivo Xcode para assinar uma app com código incorporado.|Verwende für Apps mit eingebettetem Code ein Xcode-Archiv.
The IPA has conflicting or unsupported paths.|L’IPA contient des chemins incompatibles ou en conflit.|L’IPA contiene percorsi incompatibili o in conflitto.|El IPA contiene rutas incompatibles o en conflicto.|O IPA contém caminhos incompatíveis ou em conflito.|Die IPA enthält widersprüchliche oder nicht unterstützte Pfade.
Could not read this IPA.|Impossible de lire cette IPA.|Impossibile leggere questa IPA.|No se pudo leer este IPA.|Não foi possível ler este IPA.|Diese IPA konnte nicht gelesen werden.
NXNative Flex is already using this configuration.|NXNative Flex utilise déjà ces réglages.|NXNative Flex sta già usando questa configurazione.|NXNative Flex ya está usando esta configuración.|O NXNative Flex já está a usar esta configuração.|NXNative Flex verwendet diese Konfiguration bereits.
Remove this job from the queue. Any unavailable export is kept for recovery.|Retire la tâche de la file. Tout export indisponible est conservé pour récupération.|Rimuove l’attività dalla coda. Le esportazioni non disponibili sono conservate per il recupero.|Elimina la tarea de la cola. Las exportaciones no disponibles se conservan para recuperarlas.|Remove a tarefa da fila. As exportações indisponíveis são mantidas para recuperação.|Entfernt den Auftrag aus der Warteschlange. Nicht verfügbare Exporte bleiben zur Wiederherstellung erhalten.
The provisioning profile signing certificates could not be verified.|Impossible de vérifier les certificats du profil de provisionnement.|Impossibile verificare i certificati del profilo di provisioning.|No se pudieron verificar los certificados del perfil de aprovisionamiento.|Não foi possível verificar os certificados do perfil de aprovisionamento.|Die Zertifikate des Bereitstellungsprofils konnten nicht verifiziert werden.
Installation could not be completed. Open the job log for details.|L’installation a échoué. Ouvrez le journal de la tâche pour les détails.|Installazione non completata. Apri il registro dell’attività per i dettagli.|No se pudo completar la instalación. Abre el registro de la tarea para ver los detalles.|Não foi possível concluir a instalação. Abra o registo da tarefa para ver os detalhes.|Die Installation konnte nicht abgeschlossen werden. Öffne das Auftragsprotokoll für Details.
Register the selected device with this team in Xcode, then try again.|Enregistrez l’appareil sélectionné auprès de cette équipe dans Xcode, puis réessayez.|Registra il dispositivo selezionato con questo team in Xcode e riprova.|Registra el dispositivo seleccionado con este equipo en Xcode e inténtalo de nuevo.|Registe o dispositivo selecionado nesta equipa no Xcode e tente novamente.|Registriere das Gerät in Xcode für dieses Team und versuche es erneut.
The IPA catalog is too large.|Le catalogue de l’IPA est trop volumineux.|Il catalogo dell’IPA è troppo grande.|El catálogo de la IPA es demasiado grande.|O catálogo do IPA é demasiado grande.|Das Verzeichnis der IPA ist zu groß.
Exports to recover|Exports à récupérer|Esportazioni da recuperare|Exportaciones por recuperar|Exportações a recuperar|Wiederherstellbare Exporte
Recover export|Récupérer l’export|Recupera esportazione|Recuperar exportación|Recuperar exportação|Export wiederherstellen
Recovering export|Récupération de l’export|Recupero dell’esportazione|Recuperando la exportación|A recuperar a exportação|Export wird wiederhergestellt
Export recovered|Export récupéré|Esportazione recuperata|Exportación recuperada|Exportação recuperada|Export wiederhergestellt
Remove task and keep export…|Retirer la tâche et conserver l’export…|Rimuovi l’attività e conserva l’esportazione…|Retirar la tarea y conservar la exportación…|Remover tarefa e manter a exportação…|Auftrag entfernen und Export behalten…
Remove this task from the queue?|Retirer cette tâche de la file ?|Rimuovere questa attività dalla coda?|¿Retirar esta tarea de la cola?|Remover esta tarefa da fila?|Diesen Auftrag aus der Warteschlange entfernen?
Remove task|Retirer la tâche|Rimuovi attività|Retirar tarea|Remover tarefa|Auftrag entfernen
Removing queue task|Retrait de la tâche|Rimozione dell’attività|Retirando la tarea|A remover a tarefa|Auftrag wird entfernt
Queue task removed|Tâche retirée|Attività rimossa|Tarea retirada|Tarefa removida|Auftrag entfernt
The files are kept. You can recover an available export from the queue.|Les fichiers sont conservés. Un export disponible peut être récupéré depuis la file.|I file vengono conservati. Puoi recuperare un’esportazione disponibile dalla coda.|Los archivos se conservan. Puedes recuperar una exportación disponible desde la cola.|Os ficheiros são mantidos. Pode recuperar uma exportação disponível a partir da fila.|Die Dateien bleiben erhalten. Ein verfügbarer Export kann über die Warteschlange wiederhergestellt werden.
The saved export is unavailable.|L’export enregistré est indisponible.|L’esportazione salvata non è disponibile.|La exportación guardada no está disponible.|A exportação guardada não está disponível.|Der gespeicherte Export ist nicht verfügbar.
The IPA catalog has an invalid entry count.|Le nombre d’entrées du catalogue IPA est invalide.|Il numero di voci del catalogo IPA non è valido.|El número de entradas del catálogo de la IPA no es válido.|O número de entradas do catálogo do IPA é inválido.|Die Anzahl der Einträge im IPA-Verzeichnis ist ungültig.
The IPA uses an unsupported compression method.|L’IPA utilise une méthode de compression non prise en charge.|L’IPA usa un metodo di compressione non supportato.|La IPA usa un método de compresión no compatible.|O IPA usa um método de compressão não suportado.|Die IPA verwendet eine nicht unterstützte Kompressionsmethode.
Locate export folder…|Localiser le dossier d’export…|Trova la cartella di esportazione…|Localizar la carpeta de exportación…|Localizar a pasta de exportação…|Exportordner suchen…
Forget recovery entry…|Oublier cette récupération…|Dimentica la voce di recupero…|Olvidar esta recuperación…|Esquecer esta recuperação…|Wiederherstellungseintrag vergessen…
Recovery actions|Actions de récupération|Azioni di recupero|Acciones de recuperación|Ações de recuperação|Wiederherstellungsaktionen
Forget this recovery entry?|Oublier cette récupération ?|Dimenticare questa voce di recupero?|¿Olvidar esta recuperación?|Esquecer esta recuperação?|Diesen Wiederherstellungseintrag vergessen?
Forget recovery entry|Oublier la récupération|Dimentica la voce di recupero|Olvidar la recuperación|Esquecer a recuperação|Wiederherstellungseintrag vergessen
The files are kept.|Les fichiers sont conservés.|I file vengono conservati.|Los archivos se conservan.|Os ficheiros são mantidos.|Die Dateien bleiben erhalten.
Choose the original export folder on the reconnected volume.|Choisissez le dossier d’export d’origine sur le volume reconnecté.|Scegli la cartella di esportazione originale sul volume ricollegato.|Elige la carpeta de exportación original en el volumen reconectado.|Escolha a pasta de exportação original no volume ligado novamente.|Wähle den ursprünglichen Exportordner auf dem erneut verbundenen Volume.
"""
}
