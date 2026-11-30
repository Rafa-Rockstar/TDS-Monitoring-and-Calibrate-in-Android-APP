#include <WiFi.h>        // Ativa o rádio Wi-Fi e camada TCP/IP
#include <PubSubClient.h> // Formata os dados no protocolo MQTT
#include <Wire.h>        // Comunicação I2C (pinos SDA e SCL)
#include <ADS1115.h>     // Leitura e conversão do ADC ADS1115
#include <Preferences.h> // Biblioteca nativa para salvar dados na Memória Flash

// ---------------- CONFIGURAÇÕES DE REDE ----------------
const char* ssid = "pc_rafao";
const char* password = "trojan456";

// ---------------- CONFIGURAÇÕES MQTT -------------------
const char* mqtt_server = "172.20.10.4"; // IPv4 do seu notebook na rede
const int mqtt_port = 1883;               // Porta TCP padrão 
const char* topic_leitura = "tds/leitura"; 
const char* topic_calibracao = "tds/calibracao";

WiFiClient espClient; 
PubSubClient client(espClient); 
Preferences memoria; // Objeto que gerencia a memória permanente

// Inicialização específica da biblioteca Alkonosst ADS1115
using namespace ADS1115;
ADS1115_ADC ads(I2CAddress::Gnd);

// ---------------- VARIÁVEIS DO SENSOR ------------------
float fatorK = 1.0; 
unsigned long ultimaLeitura = 0;

void setup_wifi() {
  delay(10);
  Serial.println();
  Serial.print("A ligar à rede: ");
  Serial.println(ssid);
  
  WiFi.begin(ssid, password);
  
  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print(".");
  }
  Serial.println("\nWiFi conectado! IP: ");
  Serial.println(WiFi.localIP());
}

void callback(char* topic, byte* payload, unsigned int length) {
  String mensagem = "";
  for (int i = 0; i < length; i++) {
    mensagem += (char)payload[i];
  }
  
  if (String(topic) == topic_calibracao) {
    float novoFator = mensagem.toFloat();
    if (novoFator > 0) {
      fatorK = novoFator;
      
      // Grava o novo Fator K permanentemente na memória Flash
      memoria.putFloat("fator_salvo", fatorK);
      
      Serial.print("--> NOVO FATOR K RECEBIDO E SALVO NA FLASH: ");
      Serial.println(fatorK);
    }
  }
}

void reconnect() {
  while (!client.connected()) {
    Serial.print("A ligar ao broker MQTT...");
    String clientId = "ESP32_TDS_";
    clientId += String(random(0, 1000));
    
    if (client.connect(clientId.c_str())) {
      Serial.println("Conectado!");
      client.subscribe(topic_calibracao);
    } else {
      Serial.print("Falha, rc=");
      Serial.print(client.state());
      Serial.println(" Nova tentativa em 5 segundos...");
      delay(5000);
    }
  }
}

void setup() {
  Serial.begin(115200);

  //Abre a partição "calibracao" e recupera o último Fator K salvo, se nao houver, ent define como 1.0
  memoria.begin("calibracao", false);
  fatorK = memoria.getFloat("fator_salvo", 1.0);
  Serial.print("Fator K recuperado da memoria Flash: ");
  Serial.println(fatorK);

  setup_wifi();
  
  client.setServer(mqtt_server, mqtt_port);
  client.setCallback(callback);
  
  // Inicializa barramento I2C nos pinos 22 e 23
  Wire.begin(22, 23);
  
  // Configura e inicializa a biblioteca do Alkonosst
  Status status = ads.init();
  if (status != Status::Ok) {
    Serial.println("Falha ao inicializar o ADS1115! Verifique as ligações.");
    while (1);
  }
  
  // Configura a leitura para o pino A0 (Single-Ended)
  ads.setMux(Mux::P0_GND); 
  
  // Configura a taxa de amostragem para 8 SPS (ativa o filtro de rejeição de 60Hz)
  ads.setDataRate(DataRate::SPS_8); 
  
  Serial.println("ADS1115 inicializado com sucesso.");
}

void loop() {
  if (!client.connected()) {
    reconnect();
  }
  client.loop(); 

  unsigned long agora = millis();
  
  // Executa a cada 2 segundos
  if (agora - ultimaLeitura > 2000) {
    ultimaLeitura = agora;

    // 1. Dá ordem para o chip iniciar uma conversão
    ads.startSingleShotConversion();
    delay(10); // Aguarda um momento para a leitura física estabilizar
    
    float voltagem = 0.0;
    // 2. Puxa a leitura já convertida para Volts pela biblioteca
    Status status = ads.readConversionVoltage(voltagem);
    
    if (status == Status::Ok) {
      // 3. Calcula o TDS multiplicando pela calibração (fatorK)
      float condutividade_ppm = (voltagem * 1000.0) * fatorK; 
      if (voltagem < 0.01) {
        condutividade_ppm = 0;
      }

      // 4. Converte o número para texto (com 1 casa decimal)
      String payload = String(condutividade_ppm, 1); 
      
      // 5. Publica no tópico para o seu aplicativo Flutter
      client.publish(topic_leitura, payload.c_str());
      
      // Impressão atualizada com 5 casas decimais
      Serial.print("Tensão: "); Serial.print(voltagem, 4); Serial.print("V");  //"voltagem, Casas decimais apos a virgula"
      Serial.print(" | Fator K: "); Serial.print(fatorK, 4);
      Serial.print(" | Publicado MQTT: "); Serial.print(payload); Serial.println(" ppm");
    } else {
      Serial.println("Erro de leitura no barramento I2C do ADS.");
    }
  }
}