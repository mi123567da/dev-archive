extends RefCounted

const SKY: Texture2D = preload("res://assets/map/huashan-hd/mountain-sky.png")
const WEST: Texture2D = preload("res://assets/map/districts_v2/west-forge-far.png")
const EAST: Texture2D = preload("res://assets/map/districts_v2/east-golden-far.png")
const STONE: Texture2D = preload("res://assets/map/huashan-hd/path-strip.png")
const MIST: Texture2D = preload("res://assets/map/foothill-courtyard/silver-mist.png")
const LAMP: Texture2D = preload("res://assets/map/foothill-courtyard/stone-lamp.png")
const FRAME: Rect2 = Rect2(0, 0, 1280, 720)
const LIGHTS: Array[Vector3] = [
	Vector3(740, 477, 1.12), Vector3(857, 360, 0.78), Vector3(657, 266, 0.88),
	Vector3(1185, 397, 1.02), Vector3(697, 552, 0.76), Vector3(898, 244, 0.63),
	Vector3(792, 400, 0.81), Vector3(1236, 290, 0.72), Vector3(643, 422, 1.06),
	Vector3(1138, 514, 0.72), Vector3(775, 573, 0.61), Vector3(712, 337, 0.69),
	Vector3(835, 510, 0.92), Vector3(662, 617, 0.73), Vector3(1156, 245, 0.62),
	Vector3(884, 440, 0.77), Vector3(1246, 474, 0.83)
]

const DAYBREAK: String = """
<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="510" viewBox="0 0 1280 510">
<defs>
 <linearGradient id="sky" x2="0%" y2="100%">
  <stop stop-color="#39717c" stop-opacity=".45"/>
  <stop offset=".21" stop-color="#99b6ae" stop-opacity=".64"/>
  <stop offset=".48" stop-color="#ffdc9e" stop-opacity=".94"/>
  <stop offset=".76" stop-color="#ffd492"/>
  <stop offset="1" stop-color="#ffca92" stop-opacity="0"/>
 </linearGradient>
 <radialGradient id="dawn">
  <stop stop-color="#fffde2"/>
  <stop offset=".19" stop-color="#ffe49f"/>
  <stop offset=".38" stop-color="#ffc679" stop-opacity=".84"/>
  <stop offset=".67" stop-color="#ffcc87" stop-opacity=".34"/>
  <stop offset="1" stop-color="#ffce93" stop-opacity="0"/>
 </radialGradient>
 <linearGradient id="sun" x2="0%" y2="100%">
  <stop stop-color="#ffffed"/><stop offset="1" stop-color="#fff9d4"/>
 </linearGradient>
</defs>
<path fill="url(#sky)" d="M0 0H1280V510H0Z"/>
<ellipse fill="url(#dawn)" cx="797" cy="197" rx="427" ry="273"/>
<circle fill="url(#sun)" cx="797" cy="197" r="47"/>
<path fill="#fff0c1" opacity=".64" d="M666 193Q738 191 773 196L743 196L793 200L693 197Z
 M795 228Q835 224 874 224L893 226L821 227L856 229L761 231Z"/>
<path fill="#fffbd7" opacity=".53" d="M814 168L889 164L859 168L922 166L865 170Z
 M766 206L680 204L727 203Z M807 233L888 230L847 234Z"/>
<path fill="#344b4c" opacity=".86" d="M969 149Q964 144 953 143Q962 141 971 147Q978 137 988 138Q978 141 973 151L975 155L971 152L968 154Z
 M1003 130Q1003 124 995 118Q1001 119 1005 127Q1012 123 1022 126Q1012 125 1005 131L1004 134Z
 M1031 154L1024 148L1029 149L1032 152Q1034 149 1043 150L1035 152L1032 156Z"/>
</svg>
"""

const WASH: String = """
<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360" viewBox="0 0 1280 720">
<defs>
 <linearGradient id="ink">
  <stop stop-color="#04151c" stop-opacity=".97"/>
  <stop offset=".33" stop-color="#062025" stop-opacity=".94"/>
  <stop offset=".41" stop-color="#08252a" stop-opacity=".91"/>
  <stop offset=".45" stop-color="#09272c" stop-opacity=".84"/>
  <stop offset=".49" stop-color="#103139" stop-opacity=".64"/>
  <stop offset=".54" stop-color="#183b41" stop-opacity=".29"/>
  <stop offset=".59" stop-color="#28484a" stop-opacity=".05"/>
  <stop offset=".63" stop-color="#28484a" stop-opacity="0"/>
  <stop offset=".88" stop-color="#0c303a" stop-opacity="0"/>
  <stop offset="1" stop-color="#0a2833" stop-opacity=".24"/>
 </linearGradient>
 <linearGradient id="depth" x2="0%" y2="100%">
  <stop stop-color="#092738" stop-opacity=".22"/>
  <stop offset=".22" stop-color="#203a40" stop-opacity="0"/>
  <stop offset=".59" stop-color="#12404c" stop-opacity="0"/>
  <stop offset=".77" stop-color="#13404b" stop-opacity=".29"/>
  <stop offset="1" stop-color="#051c28" stop-opacity=".85"/>
 </linearGradient>
 <radialGradient id="haze">
  <stop stop-color="#fff7d6" stop-opacity=".86"/>
  <stop offset=".4" stop-color="#ffdd98" stop-opacity=".46"/>
  <stop offset="1" stop-color="#ffcd8e" stop-opacity="0"/>
 </radialGradient>
</defs>
<ellipse fill="url(#haze)" cx="798" cy="309" rx="182" ry="149" opacity=".86"/>
<ellipse fill="url(#haze)" cx="1014" cy="436" rx="207" ry="151" opacity=".8"/>
<path fill="#fff7d0" opacity=".10" d="M794 218L1122 613L1012 625Z M771 229L886 576L926 572Z"/>
<path fill="url(#depth)" d="M0 0H1280V720H0Z"/>
<path fill="url(#ink)" d="M0 0H1280V720H0Z"/>
</svg>
"""

const EMBER: String = """
<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<defs>
 <radialGradient id="light">
  <stop stop-color="#fff6b4"/><stop offset=".13" stop-color="#ffc861" stop-opacity=".92"/>
  <stop offset=".33" stop-color="#ff9139" stop-opacity=".38"/>
  <stop offset="1" stop-color="#ff8136" stop-opacity="0"/>
 </radialGradient>
</defs>
<circle cx="32" cy="32" r="32" fill="url(#light)"/>
<path fill="#ffffdd" d="M32 37C25 34 33 29 34 23C33 29 39 34 32 37Z"/>
</svg>
"""

const VILLAGE: String = """
<svg xmlns="http://www.w3.org/2000/svg" width="264" height="144" viewBox="648 488 264 144">
<defs>
 <radialGradient id="hill">
  <stop stop-color="#364c50"/><stop offset=".53" stop-color="#344c51" stop-opacity=".86"/>
  <stop offset="1" stop-color="#375050" stop-opacity="0"/>
 </radialGradient>
 <linearGradient id="bank" x2="0%" y2="100%">
  <stop stop-color="#42585c"/><stop offset=".47" stop-color="#284953" stop-opacity=".72"/>
  <stop offset="1" stop-color="#234750" stop-opacity="0"/>
 </linearGradient>
 <linearGradient id="water" x2="0%" y2="100%">
  <stop stop-color="#ffeab2" stop-opacity=".38"/><stop offset=".43" stop-color="#ffdd96" stop-opacity=".67"/>
  <stop offset="1" stop-color="#a9c7ba" stop-opacity="0"/>
 </linearGradient>
 <linearGradient id="wall" x2="0%" y2="100%">
  <stop stop-color="#283841"/><stop offset="1" stop-color="#bb8956"/>
 </linearGradient>
 <radialGradient id="window">
  <stop stop-color="#ffe48b" stop-opacity=".85"/><stop offset=".3" stop-color="#ff9b3c" stop-opacity=".43"/>
  <stop offset="1" stop-color="#ff8025" stop-opacity="0"/>
 </radialGradient>
</defs>
<g id="valley">
 <ellipse fill="url(#hill)" cx="819" cy="538" rx="87" ry="27"/>
 <path fill="url(#bank)" opacity=".6" d="M754 533L778 527L795 523L800 518L816 521L824 517L845 513L853 520L860 524L870 527L863 530L871 535L849 540L825 544L770 539Z"/>
 <path fill="#6b7268" opacity=".73" d="M769 527L782 525L792 518L795 518L812 525L809 527V532L803 530L799 533L785 532L781 527Z
 M808 516L819 511L821 512L824 509L832 513L836 512L830 516L831 521L811 523Z"/>
 <path fill="#3d4c4b" opacity=".84" d="M778 522Q788 522 793 516L804 520L811 520L805 524L790 522L784 525Z
 M805 514L820 510L821 507L828 511L836 511L831 514L821 512L810 517Z M833 523L844 517L853 520L859 520L853 524L844 522Z"/>
 <path fill="#fbe3a0" d="M784 525H787V527H784Z M790 524H792V526H790Z M801 525H803V527H801Z
 M814 516H816V518H814Z M819 515H821V517H819Z M826 515H828V517H826Z M845 524H848V526H845Z"/>
 <path fill="none" stroke="#f9daa4" stroke-width=".9" opacity=".53" d="M782 530Q806 530 825 526L867 526M808 510L821 508L827 510"/>
 <path fill="url(#water)" d="M798 531Q838 529 810 542C789 551 823 547 841 555Q856 562 821 571Q788 586 769 588C736 599 756 602 796 621L753 622C720 602 735 593 754 587L763 586L760 585L795 578Q822 570 835 562Q843 557 810 551C785 548 818 540 820 535Q822 531 798 531Z"/>
 <path fill="#ffedae" opacity=".74" d="M804 547L817 547L811 549Z M824 555L840 556L826 557Z M817 567L836 565L831 567Z M786 583L804 578L801 581Z M762 589L776 588L769 590Z M731 598L754 597L741 599Z"/>
 <path fill="#546866" d="M798 576L819 573L810 576Z M824 566L848 564L834 566Z M746 601L769 599L758 602Z M750 591L775 590L764 592Z"/>
</g>
<g id="hamlet">
 <ellipse fill="url(#hill)" cx="729" cy="563" rx="74" ry="26"/>
 <path fill="url(#bank)" d="M682 555L697 551L703 553L718 546L734 547L754 536L762 538L770 535L781 542L786 550L804 550L802 554L814 556L807 557L815 558L808 561L809 563L803 564L791 573L775 578L748 585L723 591L699 583L690 575L694 571L684 565L687 560Z"/>
 <path fill="#263e45" opacity=".77" d="M683 553L697 550L692 549L702 546L696 547L698 544L704 543L705 540L709 539L709 545L721 551L726 549L731 554L723 559L717 558L704 563L687 558Z
 M745 547L749 544L745 543L752 541L747 540L754 538L753 536L757 533L758 538L763 540L760 541L765 543L759 544L765 549Z
 M779 550L791 545L785 543L791 543L790 539L795 540L797 535L800 538L799 541L806 543L800 544L804 546L800 547L807 551L791 556Z"/>
 <path fill="url(#wall)" d="M709 553L721 549L731 553L730 563L719 564L709 561Z
 M760 545L772 539L785 546L785 555L761 555Z M729 554L746 546L761 554L760 569L749 574L730 570Z
 M767 559L784 552L793 560V570L771 572Z"/>
 <path fill="#172e38" d="M732 557L747 558L746 573L730 570Z M777 562L778 573L765 572L765 561Z
 M708 554L719 555V563L709 561Z M760 547L769 546V554L760 553Z"/>
 <path fill="#263d42" d="M701 550Q710 551 717 544L724 547L734 547L732 553L722 552L715 555L705 554Z
 M753 543Q761 544 771 535Q782 544 792 541L786 547L775 547L771 543L767 547L759 547Z
 M717 550Q733 552 745 540Q755 549 769 547L764 553L756 554L751 552L745 549L739 556L724 555Z
 M753 558Q773 558 782 549Q789 556 802 554L797 559L786 560L782 557L775 562L760 562Z"/>
 <path fill="#102b37" d="M720 553Q738 557 745 546L756 553L745 550L740 556L730 558L727 557Z M759 560L771 560L782 554L776 562L763 563Z"/>
 <path fill="none" stroke="#ebbc7b" stroke-width="1.1" d="M701 550Q713 551 717 544L724 546M721 550Q734 551 745 540L758 547L766 547
 M756 543Q766 541 771 535L779 540M756 558Q771 558 782 549L789 554M745 550L746 570M781 558V568"/>
 <path fill="#d98e45" d="M711 556H717V560H711Z M732 560H744V565H732Z M748 558H757V564H748Z M770 564H779V568H770Z M774 547H782V551H774Z"/>
 <g fill="url(#window)">
  <ellipse cx="738" cy="562" rx="19" ry="14"/><ellipse cx="775" cy="566" rx="14" ry="10"/>
  <ellipse cx="778" cy="549" rx="12" ry="8"/><ellipse cx="715" cy="558" rx="10" ry="8"/>
 </g>
 <path fill="#fff0ab" d="M712 556H714V559H712Z M716 556H718V559H716Z M733 560H736V564H733Z M738 560H740V564H738Z M742 559H744V564H742Z
 M749 558H752V562H749Z M754 558H756V562H754Z M770 564H773V567H770Z M775 563H777V567H775Z M779 563H780V567H779Z
 M775 547H777V550H775Z M779 547H781V550H779Z"/>
 <path fill="url(#bank)" d="M695 577L707 570L721 571L729 567L742 573L754 570L765 571L768 575L779 572L799 571L789 577L776 578L765 582L751 583L726 604L698 610Z"/>
 <ellipse fill="url(#hill)" cx="845" cy="590" rx="66" ry="24"/>
 <path fill="url(#bank)" d="M774 602L795 594L816 578L829 576L843 566L853 570L865 563L870 565L873 573L881 569L877 578L885 576L889 581L884 586L899 594L848 613L803 609Z"/>
 <path fill="#203f48" d="M811 574Q828 576 835 565Q843 572 859 569L852 575L844 576V585L826 590L821 579Z"/>
 <path fill="none" stroke="#dfbd83" stroke-width="1.2" d="M813 574Q824 576 835 565L841 570L850 570"/>
 <ellipse fill="url(#window)" cx="834" cy="580" rx="16" ry="11"/>
 <path fill="#ffda88" d="M827 579L831 578V582H827Z M833 578H835V582H833Z M838 577H841V581H838Z"/>
 <path fill="#203c44" opacity=".85" d="M847 583L858 578L854 577L859 575L856 573L861 571L858 569L863 566L864 561L867 567L871 569L867 570L870 572L867 572L873 578L867 577L874 582L866 582L863 585Z
 M790 567L797 562L793 560L798 559L796 556L801 553L801 548L804 554L807 556L804 557L809 560L805 561L812 565L803 564L802 568Z
 M709 578L715 574L710 573L716 571L712 568L718 565L718 559L721 564L725 566L721 567L727 571L722 571L728 575L719 574L715 578Z"/>
 <path fill="none" stroke="#8c8868" stroke-width=".8" d="M799 556L802 551M858 572L863 569L864 566M719 563L722 565"/>
</g>
<g id="smoke" fill="#fff1d4">
 <path opacity=".45" d="M757 546Q759 539 742 536C730 532 734 527 723 527Q735 526 739 531Q742 535 752 535Q765 536 757 546Z"/>
 <path opacity=".34" d="M742 531Q752 526 733 523Q724 518 710 520C716 516 733 518 737 523Q756 525 742 531Z M836 563Q843 558 829 553Q817 549 828 545Q819 549 835 553Q847 558 836 563Z"/>
 <path opacity=".25" d="M704 570L742 569L781 572L738 571Z M793 585L878 580L844 581Z M783 553L829 551L810 553Z"/>
 <path opacity=".17" d="M768 534Q810 529 884 535Q850 534 848 538L818 535L834 537Z M681 576Q708 573 754 577L733 577L747 580Z"/>
</g>
</svg>
"""

const FAMILY: String = """
<svg xmlns="http://www.w3.org/2000/svg" width="340" height="310" viewBox="890 310 340 310">
<defs>
 <radialGradient id="shadow">
  <stop stop-color="#020b14"/><stop offset=".6" stop-color="#020c13" stop-opacity=".8"/>
  <stop offset="1" stop-color="#02101a" stop-opacity="0"/>
 </radialGradient>
 <linearGradient id="silk" x1="0%" x2="92%" y2="38%">
  <stop stop-color="#ffe6ac"/><stop offset=".09" stop-color="#b0b595"/>
  <stop offset=".23" stop-color="#567879"/><stop offset=".52" stop-color="#244651"/>
  <stop offset="1" stop-color="#10232e"/>
 </linearGradient>
 <linearGradient id="robe" x1="0%" y1="35%" x2="94%" y2="58%">
  <stop stop-color="#9baca0"/><stop offset=".17" stop-color="#496a6b"/>
  <stop offset=".56" stop-color="#203d49"/><stop offset="1" stop-color="#0c1b29"/>
 </linearGradient>
 <linearGradient id="fold" x1="12%" y1="100%" x2="93%" y2="20%">
  <stop stop-color="#132735"/><stop offset=".51" stop-color="#30545c"/>
  <stop offset="1" stop-color="#68847e"/>
 </linearGradient>
 <linearGradient id="hair" x1="0%" y1="25%" x2="66%" y2="68%">
  <stop stop-color="#704f3b"/><stop offset=".14" stop-color="#352e2c"/>
  <stop offset=".42" stop-color="#161c24"/><stop offset="1" stop-color="#08121c"/>
 </linearGradient>
 <linearGradient id="skin" x1="5%" y1="0%" x2="49%" y2="81%">
  <stop stop-color="#ffd790"/><stop offset=".3" stop-color="#af7050"/>
  <stop offset=".7" stop-color="#533835"/><stop offset="1" stop-color="#31232a"/>
 </linearGradient>
 <linearGradient id="gold" x1="0%" y1="0%" x2="80%" y2="65%">
  <stop stop-color="#fff5c6"/><stop offset=".43" stop-color="#d5a963"/>
  <stop offset="1" stop-color="#895838"/>
 </linearGradient>
 <linearGradient id="hemp" x1="0%" y1="8%" x2="78%" y2="60%">
  <stop stop-color="#fff0be"/><stop offset=".17" stop-color="#bd9b72"/>
  <stop offset=".5" stop-color="#786251"/><stop offset="1" stop-color="#312e32"/>
 </linearGradient>
 <linearGradient id="ribbon" x1="0%" y1="15%" x2="87%" y2="42%">
  <stop stop-color="#ff9f57"/><stop offset=".2" stop-color="#c03823"/>
  <stop offset=".49" stop-color="#782125"/><stop offset=".75" stop-color="#ba3324"/>
  <stop offset="1" stop-color="#f06738"/>
 </linearGradient>
 <linearGradient id="trousers" x1="0%" y1="5%" x2="60%" y2="70%">
  <stop stop-color="#84644a"/><stop offset=".19" stop-color="#433839"/>
  <stop offset=".49" stop-color="#211f26"/><stop offset="1" stop-color="#101824"/>
 </linearGradient>
</defs>
<g id="shadows" fill="url(#shadow)">
 <ellipse cx="970" cy="602" rx="69" ry="9"/>
 <ellipse cx="1071" cy="600" rx="51" ry="6"/>
 <ellipse cx="1212" cy="587" rx="48" ry="7"/>
</g>
<g id="train">
 <path fill="#0b1924" d="M945 452Q931 497 935 528C934 567 922 587 915 596Q931 605 956 601L982 604L1000 598Q1015 595 1025 600Q1023 590 1014 585Q989 556 975 457Z"/>
 <path fill="url(#robe)" d="M946 457C936 477 940 502 934 541Q928 584 913 594Q930 598 949 580C945 590 940 594 935 598Q967 599 984 602Q975 592 974 581Q981 596 995 597L1009 593L1022 594C999 577 996 540 982 506Q975 474 973 455Z"/>
 <path fill="#122735" d="M954 466C954 510 957 571 933 597Q942 593 949 580Q944 595 942 596L964 600Q956 567 961 532Q966 507 954 466Z"/>
 <path fill="url(#fold)" d="M961 470C976 516 963 539 986 591Q975 582 970 552Q966 573 979 600L961 598Q962 576 960 564C957 541 966 525 961 470Z"/>
 <path fill="#44676a" d="M972 480Q991 546 1007 578C989 563 987 534 972 480Z"/>
 <path fill="#61807b" d="M946 497Q944 574 924 590Q928 584 932 571Q926 587 913 594Q939 591 946 497Z"/>
 <path fill="#92a390" d="M940 477Q939 566 920 582C919 588 909 592 902 594Q937 594 940 477Z"/>
 <path fill="#fff3bf" d="M933 540Q926 587 900 594Q921 592 927 570Q932 559 933 540Z"/>
 <path fill="none" stroke="#b2905f" stroke-width="1" d="M910 592Q929 591 937 580M940 594Q957 594 963 596M973 596L980 598M994 594Q1008 589 1016 592"/>
 <path fill="none" stroke="#90a89b" opacity=".64" stroke-width=".7" d="M946 532Q943 571 930 585M964 521Q966 540 965 560M941 575Q939 581 935 585M993 562Q999 580 1006 584"/>
</g>
<g id="shoulders">
 <path fill="#382829" d="M962 382L976 382C971 397 977 395 986 403L967 425L947 400Q963 401 962 382"/>
 <path fill="#d4c9a2" d="M947 403L958 392Q963 401 977 395L984 404L956 422Z"/>
 <path fill="url(#silk)" d="M957 395C950 401 936 398 933 412Q930 421 935 433Q945 447 942 464L974 462C972 440 991 427 990 414C992 403 980 401 975 396Q961 402 957 395Z"/>
 <path fill="#1b3740" d="M942 417Q946 436 968 449L951 445L970 455Q945 452 942 417Z"/>
 <path fill="#84948a" d="M940 405Q949 400 955 398Q951 404 963 412L952 410Q955 416 963 421Q945 414 940 405Z"/>
 <path fill="#d8d1aa" d="M934 411Q937 402 950 402L956 396L955 402Q944 405 938 410Z"/>
 <path fill="url(#robe)" d="M977 405Q988 398 993 416C996 426 992 437 1000 453L1012 487L1002 497Q997 514 978 526C980 507 978 498 973 483Q966 471 972 454L974 432Z"/>
 <path fill="#132635" d="M977 430C986 442 974 474 987 489L977 483L985 504L978 499Q981 516 978 526Q997 516 1004 491L1000 485Q980 465 977 430Z"/>
 <path fill="url(#fold)" d="M980 415Q992 427 989 449Q989 463 1005 467Q999 468 994 467L1008 482C991 477 986 458 984 450Q979 441 980 415Z"/>
 <path fill="#081924" d="M978 526C989 519 997 481 1010 483L1014 494Q994 526 978 526Z"/>
 <path fill="#6d8981" d="M1008 478L1013 484Q1005 484 998 498Q992 516 978 526Q988 518 995 495Q1000 479 1008 478Z"/>
 <path fill="none" stroke="#dabb80" stroke-width="1.1" d="M1011 481Q1001 481 996 497Q988 519 978 525"/>
 <path fill="none" stroke="#b2b7a3" stroke-width="1.1" d="M987 406Q994 411 994 433Q994 449 1006 467L1010 480"/>
 <path fill="url(#silk)" d="M945 404C930 405 934 430 923 451Q917 461 918 475Q922 510 909 527Q941 520 946 481L943 452Q944 440 942 433Q947 416 945 404Z"/>
 <path fill="#0f2230" d="M942 419C943 460 926 463 926 479L934 469Q922 495 915 518Q932 516 941 488Q948 460 940 448Q945 437 942 419Z"/>
 <path fill="#405f61" d="M937 439Q937 450 926 471Q939 455 940 448Q940 469 934 478Q938 474 942 464Q944 491 922 508L927 500Q935 485 933 471L924 482Q922 469 937 439Z"/>
 <path fill="#9caca0" d="M933 420Q933 442 923 457Q922 474 918 475Q917 462 923 450Q929 438 933 420Z"/>
 <path fill="#fff4c3" d="M952 398Q936 402 934 410C930 423 930 436 924 448Q915 460 917 478L919 489Q916 513 907 528Q921 516 920 481Q918 459 926 449C934 435 931 415 939 407Z"/>
 <path fill="none" stroke="#d6ba83" stroke-width="1.4" d="M910 526Q938 513 943 479"/>
 <path fill="none" stroke="#9da78e" stroke-width=".75" d="M919 513C916 503 929 502 925 495Q921 493 923 500Q928 501 930 496C934 483 940 488 936 490M916 516C926 511 938 502 941 483"/>
 <path fill="#11202a" d="M941 450Q961 456 974 449L975 466Q958 472 940 465Z"/>
 <path fill="#42636b" d="M943 455Q949 460 972 454L966 458L974 459Q962 464 941 461Z"/>
 <path fill="none" stroke="url(#gold)" stroke-width="1" d="M941 453Q957 458 974 452M941 464Q954 469 974 462"/>
 <path fill="#d0ae74" d="M946 460L951 454L955 460L950 466Z"/>
 <path fill="#7fb9a6" d="M948 460L951 457L953 460L950 464Z"/>
 <path fill="url(#fold)" d="M952 463C971 505 965 538 1012 559Q993 555 986 549L993 559C956 536 963 495 952 463Z"/>
 <path fill="#a4ad98" d="M950 463C949 500 933 524 949 564L947 555L955 570C939 524 958 497 950 463Z"/>
 <path fill="none" stroke="#edcb87" stroke-width=".9" d="M951 462C948 499 932 525 951 566M953 464Q965 491 969 515Q976 546 1011 559"/>
</g>
<g id="mother" transform="rotate(16 968 390)">
 <path fill="url(#skin)" d="M963 372L981 363Q985 370 984 377L986 383L983 384L981 389Q981 393 974 390L965 389Z"/>
 <path fill="#ffc47e" d="M984 373L985 378Q988 382 986 383L983 384L985 382L983 379Z M982 386Q982 392 977 391L980 390Z"/>
 <path fill="#241b1d" d="M981 376L986 378L981 378Z M980 386L983 385L982 387Z"/>
 <path fill="url(#hair)" d="M962 360C956 355 954 344 961 339C965 335 970 341 974 337Q980 342 976 350C981 346 981 342 980 339Q985 348 973 358Z"/>
 <path fill="#121a23" d="M965 354C953 353 949 362 950 371C950 382 957 383 955 395C950 416 966 435 973 448Q972 438 970 432Q984 450 1002 452C981 440 979 419 974 410Q967 388 979 378Q986 371 982 363C979 356 970 354 965 354Z"/>
 <path fill="url(#hair)" d="M961 354Q944 362 952 378Q957 390 954 398Q951 417 967 433Q959 421 962 404C961 392 970 392 971 379Q981 373 977 363Z"/>
 <path fill="#302d2c" d="M954 373Q954 361 966 357Q962 363 970 375L963 368Q962 382 969 382Q967 389 961 392Q964 386 957 378Q954 372 957 364Z"/>
 <path fill="#101522" d="M970 356C978 357 987 364 984 375Q982 366 978 366Q978 377 972 380Q978 371 970 356Z"/>
 <path fill="#121822" d="M975 373C981 382 971 389 983 400Q977 397 976 387Q976 398 985 407Q971 404 975 373Z"/>
 <path fill="#997056" d="M972 380Q973 373 977 376Q979 379 975 383Q974 378 973 381Z"/>
 <path fill="#e7bf79" d="M974 383L976 382L975 390L977 393L975 397L973 393L975 390Z"/>
 <path fill="#fff0ae" d="M963 355Q949 356 949 371C949 380 955 382 954 391L951 400L955 395Q958 386 952 375Q949 365 958 359Z M957 351Q955 342 963 338Q953 339 957 351Z"/>
 <path fill="none" stroke="#966f50" stroke-width=".8" d="M967 341Q956 348 966 355M971 341Q963 350 967 355M976 342Q974 350 969 352M953 367Q957 362 960 361M957 363Q951 374 962 381M958 392Q954 410 965 425"/>
 <path fill="none" stroke="#404044" stroke-width="1.4" d="M969 360Q980 365 971 380M965 390C950 408 975 421 975 438M968 396C965 417 975 434 990 444"/>
 <path fill="none" stroke="#17232b" stroke-width=".8" d="M979 367C989 390 967 391 994 407M955 374Q946 392 954 412M969 387C973 410 997 424 997 453M975 425Q993 449 1004 447"/>
 <path fill="none" stroke="#122029" stroke-width=".58" d="M967 355Q962 334 976 342Q985 351 974 357M961 381C943 399 955 419 949 428M972 398C985 425 992 438 1013 434M973 399C986 415 1004 410 1008 422"/>
 <path fill="#dfb575" d="M948 359L988 347L986 349L950 360Z M959 353Q970 352 975 356L965 355L959 357Z"/>
 <path fill="#fff1b9" d="M955 358Q949 356 949 352Q954 352 955 356Q952 349 957 348L957 357Q961 351 964 354Q961 359 955 358Q951 363 947 360Q949 357 955 358Z"/>
 <path fill="none" stroke="#e7cb89" stroke-width=".8" d="M951 358Q946 366 946 377M949 360Q943 366 943 373"/>
 <path fill="#ffecba" d="M946 374L948 378L945 382L944 378Z M943 371L944 374L942 376L942 373Z"/>
</g>
<g id="footsteps">
 <path fill="#0c141e" d="M1039 557L1057 557L1052 588Q1055 593 1053 601L1043 602L1041 601Q1032 604 1025 601Q1023 596 1032 594L1041 586Z
 M1068 557L1086 557L1084 567L1087 588L1090 593L1090 600L1081 601L1078 600Q1074 602 1063 600L1065 596L1076 588Z"/>
 <path fill="url(#hemp)" d="M1040 565L1055 562L1050 589L1040 587L1043 580Z
 M1070 566L1083 563L1085 587L1077 588L1074 577Z"/>
 <path fill="none" stroke="#211c20" stroke-width="1.8" d="M1041 567L1053 573L1043 577L1050 584L1042 582M1072 568L1083 574L1075 578L1085 585M1077 586L1084 580"/>
 <path fill="#77614c" d="M1026 599Q1026 596 1036 593L1040 588L1046 590L1041 596Z M1066 598L1076 590L1081 590Q1075 596 1066 598Z"/>
 <path fill="#ffe4a2" d="M1025 598Q1034 595 1042 585L1042 590L1034 596Z M1043 584L1039 566L1042 567Z M1075 584L1068 565L1072 566Z"/>
 <path fill="url(#trousers)" d="M1043 509Q1044 524 1035 544L1037 547L1035 555L1040 562L1039 565Q1047 570 1057 565L1056 561L1061 548L1063 535L1067 552L1065 555L1068 565Q1078 568 1088 563L1087 559L1091 554L1089 542L1079 507Z"/>
 <path fill="#423537" d="M1054 534L1046 558L1041 554L1044 559L1054 564L1044 564L1037 552Z M1075 535L1073 553L1078 561L1069 557L1070 563L1066 555Z"/>
 <path fill="#0e1622" d="M1046 548Q1053 540 1055 531L1050 554L1045 554L1054 558L1058 550L1056 565L1063 535L1072 545L1068 525Z"/>
 <path fill="none" stroke="#92785c" stroke-width="1" d="M1036 548L1042 535M1040 561L1048 564M1067 556L1072 561L1077 561M1089 548L1089 552L1084 558"/>
</g>
<g id="chenxiang">
 <path fill="#241e25" d="M1042 495Q1045 520 1030 542L1037 540L1036 546L1051 539L1050 543L1065 524L1077 539L1088 540L1095 544Q1085 518 1080 494Z"/>
 <path fill="url(#hemp)" d="M1043 497Q1041 521 1027 545L1035 539L1033 544L1041 540L1042 542Q1051 533 1059 510L1066 522L1069 517Q1076 539 1092 541L1089 534L1098 539Q1087 522 1080 497Z"/>
 <path fill="#141920" d="M1053 514L1042 541L1043 532L1036 537L1041 527L1045 528L1046 518Z M1069 507L1078 531L1079 526L1087 535L1079 518L1078 522Z"/>
 <path fill="#ffda8c" d="M1044 510L1035 536L1036 530L1026 546L1035 526Z"/>
 <path fill="url(#skin)" d="M1051 444L1068 439L1068 456L1058 464L1047 460L1053 454Z"/>
 <path fill="#111620" d="M1051 449Q1059 457 1073 450L1076 457L1084 464L1080 482L1076 502L1040 501L1044 482L1035 466L1046 457Z"/>
 <path fill="url(#hemp)" d="M1050 454Q1058 463 1074 456L1080 461L1075 484L1081 504L1041 500L1044 474L1034 469L1039 459Z"/>
 <path fill="#28252a" d="M1050 460Q1055 464 1068 463L1059 465L1069 472L1066 477L1073 473L1072 490L1068 497Q1058 487 1058 483L1061 491L1050 487L1057 493L1043 493Q1050 479 1045 470L1058 481Z"/>
 <path fill="#715d4d" d="M1044 464L1051 470L1050 468L1065 480L1060 479L1062 484Q1056 475 1047 476Z M1062 465L1073 461L1069 471L1068 466Z"/>
 <path fill="#392d2b" d="M1040 459L1043 457Q1064 468 1077 493L1073 495Q1058 472 1040 459Z"/>
 <path fill="none" stroke="#ba8753" stroke-width=".85" d="M1041 458Q1057 467 1075 493M1072 458Q1060 464 1050 457M1047 480L1046 484L1049 483"/>
 <path fill="#5f1f20" d="M1041 491C1054 496 1074 488 1078 491L1080 502Q1058 507 1040 501Z"/>
 <path fill="url(#ribbon)" d="M1039 492Q1056 495 1070 491L1062 495L1076 493L1079 499Q1050 497 1040 501Z"/>
 <path fill="#312126" d="M1041 496L1050 498L1044 501L1049 500L1048 507L1041 505Z M1053 497L1076 496L1065 502L1072 498L1054 500Z"/>
 <path fill="url(#ribbon)" d="M1063 496Q1083 502 1095 513Q1106 524 1128 516Q1108 529 1093 518L1081 513L1093 524L1106 530Q1087 530 1078 516Z"/>
 <path fill="#211e24" d="M1081 474Q1085 480 1084 492L1089 516L1078 520Q1069 490 1071 478Z"/>
 <path fill="url(#hemp)" d="M1074 458Q1085 458 1086 478L1089 483L1084 482L1082 487L1079 484L1072 488L1072 484L1067 487Q1072 477 1070 469Q1069 461 1074 458Z"/>
 <path fill="#28232a" d="M1079 461Q1083 465 1084 473L1080 469L1084 482L1076 478L1074 484L1071 478L1075 465Z"/>
 <path fill="url(#skin)" d="M1078 514L1088 512L1088 521L1085 528L1082 530L1078 529L1077 525L1076 526L1076 520Z"/>
 <path fill="#513b31" d="M1075 497L1086 494L1088 512L1077 516Z"/>
 <path fill="none" stroke="#9d744a" stroke-width="1.2" d="M1076 499L1086 496M1078 508L1086 500M1078 511L1088 509M1087 515L1085 521"/>
 <path fill="#211e27" d="M1035 470L1046 478L1041 492L1022 501L1018 492L1030 483Z"/>
 <path fill="url(#hemp)" d="M1043 458C1036 458 1030 468 1027 481L1031 480L1032 484Q1039 481 1043 488L1048 482L1047 477L1050 473L1048 465Z"/>
 <path fill="#463838" d="M1041 463L1032 478L1036 476L1034 481L1040 479L1042 484L1045 478L1045 473L1041 476L1045 467Z"/>
 <path fill="#5d4035" d="M1019 489L1032 483L1038 494L1025 500Z"/>
 <path fill="#191c27" d="M1025 486L1030 497L1036 494L1031 492L1028 485Z"/>
 <path fill="none" stroke="#b68c5b" stroke-width="1.2" d="M1023 488L1028 499M1030 485L1035 494"/>
 <path fill="#fff2ba" d="M1020 490L1027 481Q1033 458 1043 458L1050 453L1049 457L1042 460Q1035 462 1028 482Z"/>
</g>
<g id="upturned" transform="rotate(20 1058 447)">
 <path fill="url(#skin)" d="M1040 426Q1046 416 1055 417L1069 428L1061 445L1051 450Q1046 451 1044 445L1042 444L1042 440L1038 439L1040 434Z"/>
 <path fill="#ffde96" d="M1041 433L1039 439L1043 440L1043 444L1045 444Q1046 450 1052 449Q1047 453 1043 446L1041 445L1042 441L1037 439Z"/>
 <path fill="#261b20" d="M1039 434L1045 432L1043 434Z M1042 443L1046 443L1043 444Z"/>
 <path fill="url(#hair)" d="M1062 416Q1064 402 1077 402Q1089 400 1096 412Q1088 406 1084 408C1100 415 1093 436 1119 436Q1105 441 1099 432Q1102 442 1112 445Q1092 446 1088 430Q1088 443 1098 450Q1084 448 1080 428Q1075 414 1062 416Z"/>
 <path fill="url(#ribbon)" d="M1066 415L1078 413L1080 419Q1095 414 1109 415C1131 416 1134 400 1161 403Q1142 405 1130 416C1111 432 1095 413 1077 425L1069 422Z"/>
 <path fill="#ffae67" d="M1079 418Q1091 414 1106 415C1130 417 1137 399 1162 403C1136 401 1134 418 1107 417Q1091 415 1079 420Z"/>
 <path fill="url(#ribbon)" d="M1074 420C1094 416 1096 444 1118 440Q1130 436 1148 444Q1136 441 1122 445Q1102 451 1092 435Q1084 425 1074 425Z"/>
 <path fill="url(#hair)" d="M1033 430Q1039 426 1041 419L1043 422Q1049 410 1064 412Q1060 410 1058 407Q1069 410 1075 417Q1082 418 1083 427L1080 424Q1084 436 1078 443L1082 442L1072 448L1075 451L1069 450L1066 454L1063 451L1060 454L1057 446L1056 450L1051 442L1052 434L1048 438L1046 427L1042 434L1043 427L1036 434L1038 430Z"/>
 <path fill="#362f2f" d="M1040 428Q1049 412 1061 414Q1049 416 1050 429L1047 424Z M1052 420L1055 416Q1056 426 1074 426L1066 428L1074 431Q1058 430 1052 420Z M1078 427Q1077 439 1067 441L1075 435L1069 436Z"/>
 <path fill="url(#skin)" d="M1055 439Q1054 432 1060 434Q1063 436 1058 443Q1056 444 1055 439Z"/>
 <path fill="#131622" d="M1046 424Q1048 435 1050 442Q1046 438 1046 433L1045 435L1045 427Z M1056 437Q1058 434 1059 437L1057 441Z"/>
 <path fill="none" stroke="#906448" stroke-width=".9" d="M1051 419Q1050 425 1055 430M1057 419Q1066 426 1075 422M1075 410Q1085 412 1089 421M1078 406Q1086 406 1091 412"/>
 <path fill="none" stroke="#241e22" stroke-width=".72" d="M1037 431Q1041 413 1057 415M1063 415C1072 395 1094 400 1101 421M1080 418Q1085 439 1090 449M1069 437Q1075 445 1082 444"/>
 <path fill="#fff0ad" d="M1033 430L1041 421L1040 423Q1047 411 1062 412Q1044 415 1040 427Z M1062 411Q1070 398 1088 405Q1070 400 1064 413Z"/>
 <path fill="#ea5633" d="M1066 413L1071 411L1077 415L1078 423Q1075 416 1066 413Z"/>
</g>
<g id="hands">
 <path fill="#ffebaa" d="M1001 491Q1008 480 1012 484Q1015 488 1020 490L1024 488L1028 499Q1015 512 1008 500L1005 498L1001 499Z"/>
 <path fill="url(#skin)" d="M1000 496Q1003 487 1009 485Q1012 489 1017 491L1021 493L1023 499Q1016 508 1010 501L1006 497L999 501Z"/>
 <path fill="#3d2926" d="M1008 496Q1013 494 1020 491L1026 499Q1021 501 1018 504Q1013 507 1008 496Z"/>
 <path fill="#cc8450" d="M1012 495Q1016 490 1021 490L1023 493Q1017 492 1015 497Q1011 499 1012 495Z"/>
 <path fill="none" stroke-linecap="round" stroke-width="1.45" stroke="#d38c54" d="M1008 497Q1011 503 1016 504M1009 496Q1014 501 1018 501"/>
 <path fill="none" stroke-linecap="round" stroke="#986343" stroke-width="1.15" d="M1015 497Q1017 499 1020 499M1022 490L1026 497"/>
 <path fill="#fff3c9" d="M1008 485L1011 484Q1017 493 1025 486L1025 488Q1016 495 1008 485Z"/>
</g>
</svg>
"""

static var _dawn: Texture2D
static var _wash: Texture2D
static var _ember: Texture2D
static var _village: Texture2D
static var _family: Texture2D
static var _pass: ArrayMesh
static var _peaks: ArrayMesh
static var _ledge: ArrayMesh


func _init() -> void:
	if _ledge != null:
		return
	_dawn = _illustration(DAYBREAK)
	_wash = _illustration(WASH)
	_ember = _illustration(EMBER)
	_village = _illustration(VILLAGE, 2.0)
	_family = _illustration(FAMILY, 2.0)
	_pass = _surface(WEST,
		[Vector3(0, 470, 0), Vector3(734, 1138, 0), Vector3(746, 1149, 0),
		Vector3(850, 1140, 0), Vector3(862, 1151, 0), Vector3(1280, 1534, 0)],
		[Vector3(113, 302, 0), Vector3(266, 455, 0), Vector3(341, 530, 0), Vector3(428, 617, 0)],
		[Color("ddfff5f8"), Color("e4fffaf8"), Color("fff9e6b8"), Color("ffefd900")])
	_peaks = _surface(EAST,
		[Vector3(0, 0, 0), Vector3(430, 362, 0), Vector3(1280, 1350, 0)],
		[Vector3(224, 420, 0), Vector3(304, 518, 0), Vector3(370, 598, 0),
		Vector3(412, 648, 0), Vector3(720, 1024, 0)],
		[Color("fffbec00"), Color("fffbec6e"), Color("fffceae6"), Color("fffdf4"), Color("a6d4e1")])
	_ledge = _surface(STONE,
		[Vector3(854, 100, 13), Vector3(877, 120, 9), Vector3(933, 171, 5),
		Vector3(965, 200, 3), Vector3(1020, 250, 4), Vector3(1063, 289, 3),
		Vector3(1105, 327, 0), Vector3(1180, 395, -8), Vector3(1280, 485, -23)],
		[Vector3(565, 0, 11), Vector3(588, 23, 4), Vector3(595, 30, 0),
		Vector3(602, 37, 5), Vector3(611, 46, 3), Vector3(619, 54, 12),
		Vector3(630, 65, 16), Vector3(636, 71, 24), Vector3(649, 84, 23),
		Vector3(663, 98, 37), Vector3(685, 120, 45), Vector3(701, 136, 43), Vector3(747, 182, 69)],
		[Color("ffda86"), Color("ffdf9d"), Color("ffe1a2"), Color("ac9d7b"),
		Color("596976"), Color("536774"), Color("465b6b"), Color("415665"), Color("3b5361"),
		Color("354c5c"), Color("293e4d"), Color("243a49"), Color("192d3c")])


static func _illustration(source: String, scale: float = 1.0) -> Texture2D:
	var image: Image = Image.new()
	var result: int = image.load_svg_from_string(source, scale)
	if result != OK:
		push_error("云开尾声绘图失败 " + error_string(result))
		image = Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(image)


static func _surface(texture: Texture2D, columns: Array[Vector3], rows: Array[Vector3], tints: Array[Color]) -> ArrayMesh:
	var points: PackedVector2Array = PackedVector2Array()
	var coords: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()
	var size: Vector2 = texture.get_size()
	var stride: int = columns.size()
	for row_index: int in rows.size():
		var row: Vector3 = rows[row_index]
		for column_index: int in stride:
			var column: Vector3 = columns[column_index]
			var inset: float = row.z * clampf((1010.0 - column.x) / 156.0, 0.0, 1.0)
			var crop: float = maxf(0.0, row.x + column.z - FRAME.end.y)
			points.append(Vector2(column.x + inset, row.x + column.z - crop))
			coords.append(Vector2(column.y, row.y - crop) / size)
			var tint: Color = tints[row_index]
			if texture == WEST and column.x > 734.0 and column.x < 862.0:
				tint.a = 0.0
			colors.append(tint)
			if column_index > 0 and row_index > 0:
				var last: int = points.size() - 1
				indices.append(last - stride - 1)
				indices.append(last - stride)
				indices.append(last)
				indices.append(last - stride - 1)
				indices.append(last)
				indices.append(last - 1)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = coords
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var surface: ArrayMesh = ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return surface


func paint(c: CanvasItem, t: float, petals: int) -> void:
	var clock: float = fposmod(maxf(t, 0.0), 120.0) if is_finite(t) else 0.0
	var phase: float = TAU * clock / 120.0
	c.draw_texture_rect_region(SKY, FRAME, Rect2(0, 274, 1536, 720), Color(1.24, 1.36, 0.91))
	c.draw_texture(_dawn, Vector2.ZERO)
	c.draw_mesh(_pass, WEST)
	c.draw_mesh(_peaks, EAST)
	c.draw_texture_rect(_wash, FRAME, false)
	var drift: float = 17.0 * sin(phase * 3.0)
	c.draw_texture_rect(MIST, Rect2(617 + drift, 442, 596, 132), false, Color(1.5, 1.2, 0.87, 0.67))
	c.draw_texture_rect(_village, Rect2(648, 488, 264, 144), false, Color(1.0, 1.0, 1.0, 0.82))
	c.draw_texture_rect(MIST, Rect2(617 - drift, 532, 408, 120), false, Color(1.2, 1.2, 1.0, 0.86))
	_lanterns(c, phase, clampi(petals, 0, LIGHTS.size()))
	c.draw_mesh(_ledge, STONE)
	c.draw_texture_rect(_family, Rect2(890, 310, 340, 310), false)
	c.draw_texture_rect(LAMP, Rect2(1176, 502, 74, 91), false, Color(0.55, 0.6, 0.58))
	var flicker: float = 0.81 + 0.08 * sin(phase * 67.0) + 0.07 * sin(phase * 128.0)
	c.draw_texture_rect(_ember, Rect2(1183, 514, 56, 64), false, Color(1.0, 0.94, 0.82, flicker))


func _lanterns(c: CanvasItem, phase: float, count: int) -> void:
	for index: int in count:
		var light: Vector3 = LIGHTS[index]
		var angle: float = phase * (3 + index % 3) + float(index) * 2.4 + 2.1
		var lift: float = fposmod(angle, TAU) / TAU
		var center: Vector2 = Vector2(light.x + 9.0 * sin(angle), light.y + 53.0 - lift * 106.0)
		var size: Vector2 = Vector2(31, 39) * light.z
		var alpha: float = smoothstep(0.0, 0.16, lift) * (1.0 - smoothstep(0.78, 1.0, lift))
		c.draw_texture_rect(_ember, Rect2(center - size * 0.5, size), false, Color(1.0, 1.0, 1.0, alpha))
