ERASE		:=  \033[2K\r
BLUE		:=	\033[34m
YELLOW		:=	\033[33m
GREEN		:=	\033[32m
MAGENTA		:=	\033[35m
CYAN		:=	\033[36m
BOLD		:=	\033[1m
END			:=	\033[0m

NAME		= IoT

MAKEFLAGS	+= --no-print-directory

P1_DIR		= p1
P2_DIR		= p2
PART		?= p1

P1_SERVER	= aderrajS
P1_WORKER	= aderrajSW
P2_SERVER	= aderrajS
P2_IP		= 192.168.56.110

VAGRANT		= VAGRANT_DEFAULT_PROVIDER=libvirt vagrant

all : help

help :
	@printf "$(BOLD)$(CYAN)=== $(NAME) Makefile ===$(END)\n"
	@printf "$(BLUE) > Part 1:$(END)  p1 | p1-re | p1-provision | p1-status | p1-ssh-s | p1-ssh-sw | p1-halt | p1-clean\n"
	@printf "$(BLUE) > Part 2:$(END)  p2 | p2-re | p2-provision | p2-status | p2-ssh | p2-halt | p2-clean\n"
	@printf "$(BLUE) > Global:$(END)  clean (halt all) | fclean (destroy all) | re [PART=p1|p2]\n"

# ---------------------------------- Part 1 ---------------------------------- #

p1 :
	@if virsh list --state-running --name 2>/dev/null | grep -q '^p2_'; then \
		printf "$(YELLOW) > Halting $(P2_DIR) to avoid IP/RAM conflict...$(END)\n"; \
		cd $(P2_DIR) && $(VAGRANT) halt; \
	fi
	@printf "$(BLUE) > Starting $(P1_DIR) VMs in parallel...$(END)\n"
	@cd $(P1_DIR) && $(VAGRANT) up --parallel
	@printf "$(ERASE)$(GREEN)--> $(P1_DIR) ready ($(P1_SERVER) + $(P1_WORKER)) <--$(END)\n"

p1-provision :
	@printf "$(BLUE) > Provisioning $(P1_DIR)...$(END)\n"
	@cd $(P1_DIR) && $(VAGRANT) provision
	@printf "$(ERASE)$(GREEN)--> $(P1_DIR) provisioned <--$(END)\n"

p1-status :
	@cd $(P1_DIR) && $(VAGRANT) status
	@printf "$(CYAN) > K3s nodes:$(END)\n"
	@cd $(P1_DIR) && $(VAGRANT) ssh $(P1_SERVER) -c "kubectl get nodes -o wide"

p1-ssh-s :
	@cd $(P1_DIR) && $(VAGRANT) ssh $(P1_SERVER)

p1-ssh-sw :
	@cd $(P1_DIR) && $(VAGRANT) ssh $(P1_WORKER)

p1-halt :
	@printf "$(YELLOW) > Halting $(P1_DIR) VMs...$(END)\n"
	@cd $(P1_DIR) && $(VAGRANT) halt
	@printf "$(MAGENTA)-->	$(P1_DIR) halted$(END)\n"

p1-clean :
	@printf "$(YELLOW) > Destroying $(P1_DIR) VMs...$(END)\n"
	@cd $(P1_DIR) && $(VAGRANT) destroy -f
	@printf "$(MAGENTA)-->	$(P1_DIR) destroyed$(END)\n"

p1-re :
	@$(MAKE) p1-clean
	@$(MAKE) p1

# ---------------------------------- Part 2 ---------------------------------- #

p2 :
	@if virsh list --state-running --name 2>/dev/null | grep -q '^p1_'; then \
		printf "$(YELLOW) > Halting $(P1_DIR) to avoid IP/RAM conflict...$(END)\n"; \
		cd $(P1_DIR) && $(VAGRANT) halt; \
	fi
	@printf "$(BLUE) > Starting $(P2_DIR) VM...$(END)\n"
	@cd $(P2_DIR) && $(VAGRANT) up
	@printf "$(ERASE)$(GREEN)--> $(P2_DIR) ready ($(P2_SERVER)) <--$(END)\n"

p2-provision :
	@printf "$(BLUE) > Provisioning $(P2_DIR)...$(END)\n"
	@cd $(P2_DIR) && $(VAGRANT) provision
	@printf "$(ERASE)$(GREEN)--> $(P2_DIR) provisioned <--$(END)\n"

p2-status :
	@cd $(P2_DIR) && $(VAGRANT) status
	@printf "$(CYAN) > K3s resources:$(END)\n"
	@cd $(P2_DIR) && $(VAGRANT) ssh $(P2_SERVER) -c "kubectl get nodes,pods,svc,ingress -o wide"
	@printf "$(CYAN) > Ingress routing check:$(END)\n"
	@printf "   app1.com : "; curl -s --max-time 5 -H "Host: app1.com" http://$(P2_IP)
	@printf "   app2.com : "; curl -s --max-time 5 -H "Host: app2.com" http://$(P2_IP)
	@printf "   default  : "; curl -s --max-time 5 http://$(P2_IP)

p2-ssh :
	@cd $(P2_DIR) && $(VAGRANT) ssh $(P2_SERVER)

p2-halt :
	@printf "$(YELLOW) > Halting $(P2_DIR) VM...$(END)\n"
	@cd $(P2_DIR) && $(VAGRANT) halt
	@printf "$(MAGENTA)-->	$(P2_DIR) halted$(END)\n"

p2-clean :
	@printf "$(YELLOW) > Destroying $(P2_DIR) VM...$(END)\n"
	@cd $(P2_DIR) && $(VAGRANT) destroy -f
	@printf "$(MAGENTA)-->	$(P2_DIR) destroyed$(END)\n"

p2-re :
	@$(MAKE) p2-clean
	@$(MAKE) p2

# ---------------------------------- Global ---------------------------------- #

clean : p1-halt p2-halt
	@printf "$(MAGENTA)-->	all VMs halted$(END)\n"

fclean : p1-clean p2-clean
	@printf "$(MAGENTA)-->	all VMs destroyed$(END)\n"

re :
	@$(MAKE) $(PART)-re

.PHONY: all help \
	p1 p1-provision p1-status p1-ssh-s p1-ssh-sw p1-halt p1-clean p1-re \
	p2 p2-provision p2-status p2-ssh p2-halt p2-clean p2-re \
	clean fclean re
