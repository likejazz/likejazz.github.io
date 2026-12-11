---
layout: post
title: ! 'Cross Entropy와 KL Divergence'
tags: ["Large Language Model (LLM)"]
last_modified_at: 2026/12/11 19:53:23
last_modified_history:
  - 2026/12/11 초안 작성
---

<div class="message">
크로스 엔트로피(Cross Entropy)와 KL 다이버전스(KL Divergence)의 관계를 살펴보고 이 관계가 LLM 학습에서 어떤 의미를 갖는지 정리합니다.
</div>

- [개요](#개요)
- [각 항의 의미](#각-항의-의미)
- [학습의 관점에서](#학습의-관점에서)
- [forward/reverse KL](#forwardreverse-kl)
- [SFT와 RLHF](#sft와-rlhf)


# 개요

크로스 엔트로피는 엔트로피 + KL 다이버전스(KL Divergence, 쿨백-라이블러 발산)입니다.

$$H(p, q) = H(p) + D_{KL}(p \,\|\, q)$$

여기서 p는 정답(실제) 분포, q는 모델이 예측한 분포입니다. 각 항의 의미를 하나씩 살펴보겠습니다.

# 각 항의 의미

- 크로스 엔트로피 $$H(p,q) = -\sum_i p_i \log q_i$$  
실제 분포는 p인데 q에 최적화된 코드로 인코딩할 때 필요한 평균 비트 수입니다.
- 엔트로피 $$H(p) = -\sum_i p_i \log p_i$$  
정답 분포 p 자체가 가진 불확실성입니다. p에 최적화된 코드로 인코딩할 때 필요한 최소 평균 비트 수이기도 합니다.
- KL 다이버전스 $$D_{KL}(p\,\|\,q) = \sum_i p_i \log \frac{p_i}{q_i}$$  
p 대신 q를 쓰면서 추가로 드는 비트 수로, 위 두 값의 차이에 해당합니다.

참고로 '비트'는 로그의 밑이 2일 때의 단위이고, 딥러닝 프레임워크처럼 자연로그를 쓰면 단위는 나트(nat)가 됩니다.

엔트로피는 클로드 섀넌이 정보이론(Information Theory)에서 정의한 정보량의 척도입니다. 수식의 형태가 통계역학의 엔트로피(볼츠만·깁스)와 같아서 같은 이름이 붙었습니다.

세 식을 하나로 합치면 크로스 엔트로피는 다음과 같이 분해됩니다.

$$H(p,q) = -\sum_i p_i \log q_i = \underbrace{-\sum_i p_i \log p_i}_{H(p)} + \underbrace{\sum_i p_i \log \frac{p_i}{q_i}}_{D_{KL}(p\,\|\,q)}$$

# 학습의 관점에서

CE를 최소화하는 것은 KL을 최소화하는 것과 같습니다. 학습 중에 정답 분포 p는 고정되어 있으므로 H(p)는 상수이고, 따라서 q에 대해 CE를 줄이는 것은 곧 KL을 줄이는 것입니다.

또한 KL은 항상 0 이상이므로 (깁스 부등식) CE는 항상 H(p) 이상입니다. 즉 CE를 loss로 쓰면 loss가 아무리 낮아져도 H(p) 아래로는 내려갈 수 없습니다. 스케일링 법칙에서 말하는 줄일 수 없는 손실(irreducible loss)이 바로 자연어 자체의 엔트로피에 해당합니다.

LLM의 next-token 학습에서는 한발 더 나아가 CE와 KL이 완전히 같아집니다. 정답 레이블이 정답 토큰 하나에만 확률 1을 주는 one-hot 분포라서 H(p) = 0이기 때문입니다. 사전학습과 SFT가 여기에 해당합니다. 다만 레이블 스무딩(label smoothing)을 쓰거나 증류(distillation)처럼 teacher 모델의 soft label을 정답으로 쓰면 H(p) > 0이 되어 둘은 상수만큼 차이가 납니다. 물론 그래디언트는 여전히 동일합니다.

# forward/reverse KL

KL 다이버전스는 대칭이 아닙니다. 즉 $$D_{KL}(p\|q) \neq D_{KL}(q\|p)$$ 이며, 어느 방향을 최소화하느냐에 따라 모델 q가 학습하는 분포의 모양이 달라집니다.

- forward KL $$D_{KL}(p\,\|\,q)$$  
p에서 뽑은 지점에서 평가합니다. p가 확률을 주는 곳에서 q가 0에 가까우면 페널티가 무한히 커지므로, q는 p의 모든 모드를 덮도록 넓게 퍼집니다. 이를 mode-covering(mean-seeking)이라고 합니다.
- reverse KL $$D_{KL}(q\,\|\,p)$$  
q에서 뽑은 지점에서 평가합니다. p가 낮은 곳에 q가 확률을 두면 큰 페널티를 받지만, p의 일부 모드를 놓치는 데에는 페널티가 거의 없습니다. 그래서 q는 p의 한 모드에 집중합니다. 이를 mode-seeking(zero-forcing)이라고 합니다.

<img src="https://github.com/user-attachments/assets/297b75ec-8a96-4c4d-a3d0-8a8d2116a779" width="50%">

# SFT와 RLHF
SFT에서 CE를 최소화하는 것은 데이터 분포에 대한 forward KL을 최소화하는 것, 즉 MLE(Maximum Likelihood Estimation)와 같습니다. 모델은 데이터의 모든 표현을 커버하려 하므로 출력이 다양합니다. 하지만 모드 사이의 낮은 확률 영역에도 확률을 남기기 때문에 품질이 낮은 출력이 함께 생성될 수 있습니다.

반면 RLHF는 reverse KL에 가깝습니다. RLHF의 목적 함수는 보상을 최대화하면서, 기준 모델(보통 SFT 모델) $$\pi_{ref}$$ 와의 reverse KL을 페널티로 뺍니다.

$$\max_\pi \; \mathbb{E}_{y\sim\pi}\left[r(x,y)\right] - \beta\, D_{KL}(\pi \,\|\, \pi_{ref})$$

RLHF는 기준 모델의 분포를 그대로 두되 보상이 높은 응답일수록 확률을 더 키운 분포를 reverse KL로 따라가는 과정이고, 그래서 모델은 보상이 높은 몇몇 모드로 몰리게 됩니다. RLHF를 거친 모델의 답변이 일관되고 안정적인 대신 다양성이 줄어드는 것도 이 때문입니다.

mode-seeking 특성상 어느 모드에 수렴할지는 출발점이 되는 모델에 크게 좌우됩니다. 또한 RLHF는 정책이 직접 생성한 응답으로 학습하므로, 처음부터 쓸 만한 답변을 내놓을 수 있어야 합니다. 그래서 RLHF는 보통 SFT를 마친 모델에서 시작합니다.