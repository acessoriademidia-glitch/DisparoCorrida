# Disparo Corrida

App de iPhone que mostra a imagem ao vivo de uma Canon EOS (feito para a R8), reconhece os corredores nela e dispara a câmera quando eles chegam ao ponto escolhido.

**Situação: versão 0.3, em testes. A imagem ao vivo e o foco contínuo ainda não foram confirmados numa R8.**

## O que faz

- Mostra na tela a imagem da própria Canon, pelo mesmo cabo. A câmera do iPhone fica como opção em Ajustes.
- Dispara a Canon pelo cabo USB-C. O Wi-Fi (CCAPI) fica como reserva.
- Modo **Passando de lado**: dispara quando o corredor cruza a linha.
- Modo **Vindo de frente**: dispara quando o corredor chega ao tamanho escolhido na tela.
- **Foco contínuo:** com o disparo ligado, a Canon fica focando em Servo AF até a hora da foto.
- Funciona com o iPhone deitado ou em pé, e com a Canon deitada ou em pé.
- Cada pessoa dispara uma vez, com contador de corredores.
- **Antecipar** compensa o atraso entre o comando e a foto.
- **Ensaiar sem câmera**, com a imagem do iPhone, testa só a detecção.

O reconhecimento roda no próprio iPhone. O app não grava nem envia imagens das pessoas.

## Montar

Cada envio para a branch `main` compila o app no GitHub Actions e publica o arquivo `DisparoCorrida.ipa` em **Releases**. O arquivo sai sem assinatura.

## Instalar

- **Conta Apple grátis:** precisa de um computador com Sideloadly ou AltStore. O app vence a cada 7 dias.
- **Conta paga do Apple Developer:** o fluxo `Enviar ao TestFlight` envia o app sem computador. Os dados necessários estão no começo de `.github/workflows/testflight.yml`.

## Primeiro uso

1. Ponha a R8 em modo foto, com cartão, e ligue-a.
2. Abra o app, toque em **Conectar pelo cabo**, aceite as permissões e conecte o cabo USB-C de dados.
3. Espere a imagem da Canon aparecer e toque em **Testar**. Confira se a câmera disparou e se a foto está no cartão.
4. Arraste a linha até o ponto da foto e toque em **Iniciar**.
5. Olhe as primeiras fotos e ajuste **Antecipar**.

## Créditos

Os códigos USB da Canon são os documentados pelos projetos libgphoto2 e [Open EOS Control](https://github.com/js051/open-eos-control) (Apache 2.0). Este app não tem ligação com a Canon.
