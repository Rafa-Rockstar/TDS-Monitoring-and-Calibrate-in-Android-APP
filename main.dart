import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
// Para o MqttServerClient (TCP) para comunicação local direta com o IdeaPad
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:fl_chart/fl_chart.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TDS SCADA by Rafael Vilas Boas',
      theme: ThemeData(primarySwatch: Colors.green),
      home: const TdsDashboard(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class TdsDashboard extends StatefulWidget {
  const TdsDashboard({Key? key}) : super(key: key);
  @override
  State<TdsDashboard> createState() => _TdsDashboardState();
}

class _TdsDashboardState extends State<TdsDashboard> {
  // ⚠️ ATENÇÃO: Substitua '192.168.X.X' pelo IPv4 exato do seu notebook na rede de Wi-fi.
  final MqttServerClient client = MqttServerClient('10.26.79.122', 'app_tds_${DateTime.now().millisecondsSinceEpoch}');
  String connectionState = 'Desconectado';
  double currentTds = 0.0;

  List<FlSpot> chartData = [];
  double timeX = 0;

  final TextEditingController _calibController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _connectMqtt();
  }

  Future<void> _connectMqtt() async {
    client.keepAlivePeriod = 20;
    // Alterado para a porta 1883 (a mesma que você liberou no Firewall e no local.conf)
    client.port = 1883;
    client.logging(on: true);

    client.onDisconnected = () => setState(() => connectionState = 'Desconectado');
    client.onConnected = () {
      setState(() => connectionState = 'Conectado');
      client.subscribe('tds/leitura', MqttQos.atLeastOnce);
    };

    try {
      setState(() => connectionState = 'Conectando...');
      await client.connect();
    } catch (e) {
      print('Erro de conexão: $e');
      setState(() => connectionState = 'Erro na conexão');
      client.disconnect();
      return;
    }

    client.updates!.listen((List<MqttReceivedMessage<MqttMessage>> c) {
      final MqttPublishMessage recMess = c[0].payload as MqttPublishMessage;
      final String pt = MqttPublishPayload.bytesToStringAsString(recMess.payload.message);

      if (c[0].topic == 'tds/leitura') {
        setState(() {
          currentTds = double.tryParse(pt) ?? currentTds;

          chartData.add(FlSpot(timeX, currentTds));
          timeX++;

          if (chartData.length > 20) chartData.removeAt(0);
        });
      }
    });
  }

  void _enviarCalibracao() {
    if (client.connectionStatus!.state == MqttConnectionState.connected && _calibController.text.isNotEmpty) {
      final builder = MqttClientPayloadBuilder();
      builder.addString(_calibController.text);

      client.publishMessage('tds/calibracao', MqttQos.atLeastOnce, builder.payload!);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Comando de calibração enviado!')),
      );
      _calibController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text(
              'Monitoramento TDS Remoto',
              style: TextStyle(fontSize: 18),
            ),
            Text(
              'por Rafael Vilas Boas',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w400),
            ),
          ],
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Servidor MQTT: $connectionState',
              style: TextStyle(
                color: connectionState == 'Conectado' ? Colors.green : Colors.red,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 30),

            const Text('Condutividade Atual', textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
            Text(
              '${currentTds.toStringAsFixed(1)} ppm',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 54, fontWeight: FontWeight.bold, color: Colors.greenAccent),
            ),
            const SizedBox(height: 30),

            const Text('Registro Gráfico', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 10),
            Expanded(
              child: chartData.isEmpty
                  ? const Center(child: Text('Aguardando dados do sensor...'))
                  : LineChart(
                LineChartData(
                  gridData: FlGridData(show: true),
                  titlesData: FlTitlesData(
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  borderData: FlBorderData(show: true),
                  lineBarsData: [
                    LineChartBarData(
                      spots: chartData,
                      isCurved: true,
                      color: Colors.blueAccent,
                      barWidth: 4,
                      isStrokeCapRound: true,
                      dotData: FlDotData(show: true),
                      belowBarData: BarAreaData(show: true, color: Colors.blueAccent.withOpacity(0.2)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 30),

            const Text('Calibração Remota (Fator K)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _calibController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      hintText: 'Digite o novo Fator K',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _enviarCalibracao,
                  style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24)),
                  child: const Text('CALIBRAR', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}
