---
layout: post
title: ! 'Knowledge Distillation'
tags: ["Large Language Model (LLM)"]
last_modified_at: 2026/12/13 12:57:41
last_modified_history:
  - 2026/12/10 On-Policy KD, SDFT 예제 추가
  - 2026/11/12 On-Policy 내용 추가
  - 2026/09/06 초안 작성
---

<div class="message">
Distilling the Knowledge in a Neural Network 논문을 다시 읽으며 Knowledge Distillation의 수식을 정리하고, 이를 PyTorch 코드로 옮겨 수식과 코드가 어떻게 대응되는지 한 줄씩 확인해봅니다. 온도 T를 적용한 softmax부터 soft target에 대한 cross entropy, T² 보정까지 논문의 흐름을 그대로 따라가며 구현합니다.
</div>

- [개요](#개요)
- [구조](#구조)
  - [논문 수식](#논문-수식)
  - [코드 구현](#코드-구현)
- [실험](#실험)
- [MSE와 비교](#mse와-비교)
- [On-Policy의 Reverse KL과 비교](#on-policy의-reverse-kl과-비교)
- [부록: Self-Distillation Fine Tuning](#부록-self-distillation-fine-tuning)


# 개요

[이동수님의 글](https://www.facebook.com/dongsoo.lee.104/posts/pfbid022uG2gf5KXjRdpfAWabzqPH3Fc8ZeX6ghFTsLtmtTVip8GFBSPd4tH5JkVBkWggvQl)을 읽다가 distillation 수식이 잘 기억나지 않아 논문을 다시 읽었고, 읽는 김에 코드로도 함께 구현해봤습니다. 논문의 수식과 알고리즘을 정리하고 실행 과정을 차트로 시각화했는데, 무엇보다 수식과 코드를 정확히 일치시키는 데 가장 많은 시간을 들였습니다. 물론 코딩 어시스턴트의 도움을 많이 받았지만 완성도를 높이는 마무리 작업은 Cursor로 직접 전체 코드를 꼼꼼히 리뷰하며 진행했습니다. 무엇보다 어시스턴트를 활용해도 최종 결과물은 이해하기 위해 많은 시간을 들였습니다. 그렇게 머릿속에 정리해두어야 앞으로도 두고두고 참조할 수 있기 때문이죠.

그렇다면 Knowledge Distillation에 대해 하나씩 살펴보겠습니다.

# 구조

<img src="https://github.com/user-attachments/assets/ac232fd6-513d-47b0-8d4a-41c59dafdf6f" width="60%">

원래 비전 분야에서 시작된 알고리즘이다 보니 이미지 분류 예시가 많지만, LLM에도 동일하게 적용할 수 있습니다. 다만 LLM에서는 hard distill을 할 때 true label 대신 teacher token을 사용한다는 차이가 있는데, 이 부분은 아래 Raschka의 그림이 더 도움이 될 것 같습니다.

<img src="https://github.com/user-attachments/assets/3dc3de2a-e5a2-4652-a2ff-0d26fe7b8c15" width="80%">

여기서는 soft distill을 구현하는 부분을 살펴보겠습니다.

## 논문 수식

먼저 *Distilling the Knowledge in a Neural Network*[^fn-paper] (Hinton et al., 2015) 논문의 수식부터 하나씩 살펴보겠습니다.

[^fn-paper]: <https://arxiv.org/abs/1503.02531>

(1) 온도 T를 적용한 softmax

$$
q_i = \frac{\exp(z_i/T)}{\sum_j \exp(z_j/T)}
$$

(2) 로짓 $$z_i$$에 대한 cross-entropy의 gradient

$$
\frac{\partial C}{\partial z_i}
  = \frac{1}{T}\left( q_i - p_i \right)
  = \frac{1}{T}\left(
      \frac{e^{z_i/T}}{\sum_j e^{z_j/T}}
      - \frac{e^{v_i/T}}{\sum_j e^{v_j/T}}
    \right)
$$

(3) T가 로짓 크기에 비해 충분히 클 때의 근사 ($$e^x ≈ 1 + x$$)

$$
\frac{\partial C}{\partial z_i} \approx \frac{1}{T}\left(
    \frac{1 + z_i/T}{N + \sum_j z_j/T}
    - \frac{1 + v_i/T}{N + \sum_j v_j/T}
  \right)
$$

(4) 각 transfer case별로 로짓이 zero-mean이라 가정하면
$$(∑_j z_j = ∑_j v_j = 0)$$ 수식 (3)은 다음과 같이 단순화

$$
\frac{\partial C}{\partial z_i} \approx \frac{1}{NT^2}\left( z_i - v_i \right)
$$

즉 T가 높을수록 distillation은 logit MSE에 가까워집니다.

## 코드 구현

이를 코드로 옮기면 다음과 같습니다.

<https://github.com/likejazz/knowledge-distillation>

먼저 teacher (cumbersome) 모델과 student (distilled) 모델에서 각각 logit을 추출합니다. 논문의 표기를 따라 teacher의 logit은 v, student의 logit은 z로 두겠습니다.

```python
with torch.no_grad():
    v = teacher(data)
z = student(data)
```

여기서는 설명을 위해 임의의 텐서 2개를 정의했습니다.

```python
>>> v
tensor([[ 0.5032, -7.8997,  2.9085],
        [-5.1517,  3.8629, -3.6802]])
>>> z
tensor([[ 0.9008, -0.0776,  1.1376],
        [-0.4617, -0.1822, -0.2040]])
```

logit을 온도 T로 나눈 뒤 softmax를 취해 클래스별 확률로 바꿉니다. 이 값이 논문에서 말하는 soft target p입니다.

```python
p = F.softmax(v / T, dim=-1)
```

T는 온도(temperature)로, LLM에서와 마찬가지로 값이 높을수록 분포가 더 smooth해집니다. T=1일 때와 T=3일 때를 비교해보면 차이가 분명합니다.

```python
>>> F.softmax(v / 1, dim=-1)
tensor([[0.0828, 0.0000, 0.9172],
        [0.0001, 0.9993, 0.0005]])
>>> F.softmax(v / 3, dim=-1)
tensor([[0.3039, 0.0185, 0.6776],
        [0.0438, 0.8846, 0.0716]])
```

이제 student가 teacher의 분포를 얼마나 잘 따라가는지 cross entropy로 측정합니다. 논문에서 첫 번째 목적 함수를 정의한 부분으로 soft target과의 cross entropy이며, teacher와 student가 동일한 T를 사용합니다.

$$C = -\sum_i p_i \log q_i$$

```python
log_q = F.log_softmax(z / T, dim=-1)
C = -(p * log_q).sum(dim=-1).mean()
```

각 단계의 값을 확인해보면 다음과 같습니다.

```python
>>> F.softmax(v / T, dim=-1)     # p
tensor([[0.3039, 0.0185, 0.6776],
        [0.0438, 0.8846, 0.0716]])
>>> F.log_softmax(z / T,dim=-1)  # log_q
tensor([[-1.0310, -1.3571, -0.9520],
        [-1.1592, -1.0660, -1.0733]])
>>> -(p * log_q)
tensor([[0.3134, 0.0251, 0.6451],
        [0.0508, 0.9430, 0.0768]])
```

-log_q는 logit이 클수록 작은 값, 작을수록 큰 값을 갖습니다. 여기에 teacher의 확률 p를 곱해 더하므로, teacher가 높은 확률을 준 클래스에 student도 큰 logit을 주면 loss는 줄어들고, 그렇지 않으면 커집니다. 또한 teacher의 변별력이 떨어져 p가 평평해질수록 C는 전반적으로 커집니다. 아래처럼 student의 logit을 바꿔가며 확인해보면, teacher가 정답으로 본 위치에 가장 큰 logit을 줬을 때 loss가 가장 작은걸 확인할 수 있습니다.

```python
>>> -(p * torch.log_softmax(torch.tensor([[1.0,0.0,0.0],[0.0,1.0,0.0]]), dim=-1)).sum(dim=-1)
tensor([1.2475, 0.6668])
>>> -(p * torch.log_softmax(torch.tensor([[1.0,0.0,0.0],[1.0,0.0,0.0]]), dim=-1)).sum(dim=-1)
tensor([1.2475, 1.5076])
>>> -(p * torch.log_softmax(torch.tensor([[1.0,0.0,0.0],[0.0,0.0,1.0]]), dim=-1)).sum(dim=-1)
tensor([1.2475, 1.4799])
```

다만 정답이 일치해도, 심지어 logit이 완전히 동일해도 loss가 0이 되지는 않습니다. cross entropy의 최솟값은 0이 아니라 p 자체의 entropy이기 때문입니다. entropy는 변별력이 클수록 줄어듭니다.

이 차이를 빼면 KL divergence가 됩니다. cross entropy는 p의 entropy와 forward KL의 합으로 분해할 수 있습니다. 수식 (2)는 KL에 대해서도 그대로 성립하며, 논문은 cross entropy로 표기하고 kl은 언급하지 않았지만 실제로는 forward KL을 최소화하는 것과 같습니다.

$$C = -\sum_i p_i \log q_i = \underbrace{-\sum_i p_i \log p_i}_{H(p)} + \underbrace{\sum_i p_i \log \frac{p_i}{q_i}}_{\mathrm{KL}(p\,\|\,q)}$$

마지막으로 온도가 높을 때 gradient가 지나치게 작아지지 않도록 C에 $$T^2$$을 곱해 보정합니다. 수식 (4)에 등장하는 $$1/T^2$$ 항을 상쇄하는 것이죠.

```python
soft_loss = (T**2) * C
```

# 실험

분류 문제를 풀이해봅시다.

<img src="https://github.com/user-attachments/assets/c5c97121-1e2d-4a8a-b495-c28f5c856815" width="70%">

이 같은 데이터가 있다고 가정했을 때 위 코드로 학습 시 다음과 같은 distillation이 잘 진행된 결과를 확인할 수 있습니다.

<img src="https://github.com/user-attachments/assets/ee1da56e-c68f-44f4-9ba3-f39799a3a6c8" width="100%">

# MSE와 비교

수식 (4)에서 봤듯이 온도가 충분히 높으면 soft loss는 logit MSE와 같아집니다. 그렇다면 처음부터 두 logit의 MSE를 구하면 어떨까요?

```python
with torch.no_grad():
    v = teacher(data)
z = student(data)

loss = F.mse_loss(z, v)
# or
# loss = F.cross_entropy(p, q)
```

구현이 훨씬 간단하고 실제로 distillation도 잘 됩니다. Hinton 이전에 Caruana 등이 모델 압축에 사용한 방식이 바로 이것이며, 논문은 이를 distillation의 특수한 경우로 설명합니다. 다만 KL과 완전히 같지는 않습니다.

logit MSE는 모든 클래스의 오차를 똑같이 취급하므로 꼬리 쪽의 작은 noise까지 똑같이 맞추려고 하는 문제가 있습니다. 반대로 softmax MSE를 취한다면 상위 한두 개 클래스만 보고 나머지는 무시하게 됩니다. KL은 그 중간에 있습니다. log 확률의 차이를 teacher 확률 p로 가중하므로 꼬리도 반영하지만 작게 반영합니다. 

vocab이 10만 개가 넘는 LLM에서는 꼬리가 매우 길기 때문에 LLM distillation에서 MSE보다 KL 계열 loss를 주로 사용합니다. 참고로 상단에 soft_loss 코드에서 T를 높이면 KL은 logit MSE에 가까워지고 1 이하로 낮출수록 정답 클래스 위주로 학습하게 됩니다.

# On-Policy의 Reverse KL과 비교

Hinton KD의 soft loss는 teacher 분포 p에 대한 cross-entropy(=forward KL)이고, On-Policy KD는 student 분포 q에 대한 reverse KL입니다.

$$\mathrm{KL}(q \,\|\, p) = \sum_i q_i \left( \log q_i - \log p_i \right)$$

이를 코드로 표현해보면 다음과 같습니다.

- Hinton KD: `C = -(p * log_q).sum(dim=-1).mean()`
- On-Policy KD: `C = (q * (log_q - log_p)).sum(dim=-1).mean()`

PyTorch의 functional을 이용해 보다 직관적으로 풀어보면 다음과 같습니다.

```python
log_p = F.log_softmax(v / T, dim=-1)
log_q = F.log_softmax(z / T, dim=-1)

# kl_div(input, target) = KL(target || input)
if hinton_kd:
    C = F.kl_div(log_q, log_p, reduction="batchmean", log_target=True)
elif on_policy:
    C = F.kl_div(log_p, log_q, reduction="batchmean", log_target=True)

soft_loss = (T**2) * C
```

아울러 시퀀스에 매우 중요한 차이점이 있습니다. 데이터 분포가 고정 데이터셋이나 teacher가 생성한 시퀀스 (off-policy)를 이용하는 것은 Hinton KD이고, student가 직접 생성한 시퀀스를 이용하는 것은 On-Policy KD입니다. 이처럼 student rolllouts를 이용해 reverse KL을 구해 학습하는 On-Policy KD는 다음과 같이 훨씬 더 좋은 성능을 기대할 수 있습니다.

<img src="https://raw.githubusercontent.com/likejazz/knowledge-distillation/refs/heads/master/onpolicy_seq_comparison.png" width="70%">

on-policy와 reverse KL로 학습하는 경우 student의 consistency가 처음에는 요동치지만 얼마 지나지 않아 잘 학습되어 거의 teacher까지 근접하는 것을 확인할 수 있습니다. 반면 on-policy로 학습해도 forward KL로 학습하면 기대만큼 consistency가 상승하지 않습니다. 따라서 on-policy와 reverse KL이 둘 다 중요함을 확인할 수 있습니다.

<https://github.com/likejazz/knowledge-distillation>

# 부록: Self-Distillation Fine Tuning

이를 응용해 SFT에서 On-Policy KD를 접목한 SDFT가 있습니다.

<img src="https://github.com/user-attachments/assets/dfcd506b-9f0d-4e29-b510-f7063dc23450" width="70%">

student 역할을 하는 모델이 생성한 시퀀스 (on-policy)를 프롬프트에 정답과 함께 teacher 모델에 제시하여, 두 logits의 reverse KL을 구한 뒤 학습하는 방식입니다. 이렇게 SDFT를 할 경우 naive SFT에 비해 Catastrophic Forgetting 문제가 확연히 줄어듭니다.